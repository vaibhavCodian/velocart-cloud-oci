#!/usr/bin/env bash
# ==============================================================================
if [[ -f /etc/oci/config && ! -e "${HOME}/.oci/config" ]]; then mkdir -p "${HOME}/.oci" && ln -sf /etc/oci/config "${HOME}/.oci/config"; fi
export OCI_CONFIG_FILE="${OCI_CLI_CONFIG_FILE:-${HOME}/.oci/config}"
# 04_argocd_gitops.sh - Bootstrap OKE Kubeconfig, Argo CD, OCIR & DB Secrets,
#                       PostgreSQL 16, Kafka KRaft, Internal LB & Workloads
# ==============================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=00_env.sh
source "${SCRIPT_DIR}/00_env.sh"

preflight_check

if [[ -z "${OKE_CLUSTER_ID:-}" || -z "${PRIVATE_LB_SUBNET_ID:-}" ]]; then
  log_err "OKE_CLUSTER_ID or PRIVATE_LB_SUBNET_ID missing. Run ./setup/02_terraform_apply.sh first."
  exit 1
fi

log_info "Generating OKE kubeconfig -> ${KUBECONFIG}..."
oci ce cluster create-kubeconfig \
  --cluster-id "${OKE_CLUSTER_ID}" \
  --file "${KUBECONFIG}" \
  --region "${OCI_REGION}" \
  --token-version 2.0.0 \
  --kube-endpoint PUBLIC_ENDPOINT \
  --overwrite
chmod 600 "${KUBECONFIG}"

log_info "Waiting for OKE worker nodes to register Ready..."
for _ in {1..30}; do
  READY_NODES="$(kubectl get nodes --no-headers 2>/dev/null | grep -c ' Ready' || true)"
  if [[ "${READY_NODES}" -ge 1 ]]; then
    log_ok "OKE worker pool online (${READY_NODES} Ready node(s))."
    kubectl get nodes -o wide
    break
  fi
  sleep 6
done

# 1. Install Argo CD Control Plane
log_info "Installing Argo CD control plane into namespace '${ARGOCD_NAMESPACE}'..."
kubectl create namespace "${ARGOCD_NAMESPACE}" --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n "${ARGOCD_NAMESPACE}" \
  --server-side --force-conflicts \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/v2.12.3/manifests/install.yaml

log_info "Waiting for Argo CD server deployment..."
kubectl rollout status deployment/argocd-server -n "${ARGOCD_NAMESPACE}" --timeout=240s
log_ok "Argo CD Ready."

# 2. Apply velocart Namespace, OCIR ImagePullSecret & PostgreSQL Credentials Secret
kubectl apply -f "${REPO_ROOT}/gitops/platform/namespace.yaml"

if [[ -n "${OCIR_AUTH_TOKEN:-}" ]]; then
  OCIR_DOCKER_USER="${OCIR_NAMESPACE}/${OCI_LOGIN_NAME}"
  kubectl create secret docker-registry ocir-registry-secret \
    --namespace="${K8S_NAMESPACE}" \
    --docker-server="${OCIR_HOST}" \
    --docker-username="${OCIR_DOCKER_USER}" \
    --docker-password="${OCIR_AUTH_TOKEN}" \
    --docker-email="${OCI_USERNAME}" \
    --dry-run=client -o yaml | kubectl apply -f -
  log_ok "Secret 'ocir-registry-secret' configured in namespace '${K8S_NAMESPACE}'."
fi

DATABASE_URL="postgresql://velocart_app:${POSTGRES_APP_PASSWORD}@postgres-db.velocart.svc.cluster.local:5432/velocart_db"
kubectl create secret generic velocart-db-secret \
  --namespace="${K8S_NAMESPACE}" \
  --from-literal="POSTGRES_PASSWORD=${POSTGRES_APP_PASSWORD}" \
  --from-literal="DATABASE_URL=${DATABASE_URL}" \
  --dry-run=client -o yaml | kubectl apply -f -
log_ok "Secret 'velocart-db-secret' configured in namespace '${K8S_NAMESPACE}'."

# 3. Deploy Stateful Platform Tier: PostgreSQL 16 + Kafka 3.8 KRaft + OCI Internal LB
log_info "Deploying PostgreSQL 16 StatefulSet (OCI Block Volume CSI)..."
kubectl apply -f "${REPO_ROOT}/gitops/platform/postgres/statefulset.yaml"
kubectl rollout status statefulset/postgres-db -n "${K8S_NAMESPACE}" --timeout=240s

log_info "Deploying Apache Kafka 3.8 KRaft StatefulSet & supplychain.orders topic job..."
kubectl delete job kafka-topic-init -n "${K8S_NAMESPACE}" --ignore-not-found=true
kubectl apply -f "${REPO_ROOT}/gitops/platform/kafka-kraft/statefulset.yaml"
kubectl rollout status statefulset/kafka-broker -n "${K8S_NAMESPACE}" --timeout=240s
kubectl wait --for=condition=complete job/kafka-topic-init -n "${K8S_NAMESPACE}" --timeout=120s || true

log_info "Deploying OCI Internal Flexible Load Balancer into subnet ${PRIVATE_LB_SUBNET_ID}..."
RENDERED_ILB="${REPO_ROOT}/gitops/platform/ingress-ilb/internal-lb-gateway.rendered.yaml"
sed "s|__OCI_PRIVATE_LB_SUBNET_OCID__|${PRIVATE_LB_SUBNET_ID}|g" \
  "${REPO_ROOT}/gitops/platform/ingress-ilb/internal-lb-gateway.yaml" > "${RENDERED_ILB}"
kubectl apply -f "${RENDERED_ILB}"
rm -f "${RENDERED_ILB}"

# 4. Deploy Microservices, HPAs & PodDisruptionBudgets via Kustomize
log_info "Applying VeloCart workload Kustomizations..."
kubectl apply -k "${REPO_ROOT}/gitops/workloads/storefront-ui"
kubectl apply -k "${REPO_ROOT}/gitops/workloads/order-service"
kubectl apply -k "${REPO_ROOT}/gitops/workloads/fulfillment-worker"
kubectl apply -k "${REPO_ROOT}/gitops/workloads/traffic-sim"

# 5. Register Argo CD App-of-Apps if Git remote is configured
GIT_REMOTE_URL="$(git -C "${REPO_ROOT}" config --get remote.origin.url 2>/dev/null || true)"
if [[ -n "${GIT_REMOTE_URL}" ]]; then
  log_info "Registering Argo CD App-of-Apps against ${GIT_REMOTE_URL}..."
  sed "s|https://github.com/vaibhavCodian/velocart-cloud-oci.git|${GIT_REMOTE_URL}|g" \
    "${REPO_ROOT}/gitops/root-app.yaml" | kubectl apply -f -
  for app_file in "${REPO_ROOT}"/gitops/apps/*.yaml; do
    sed "s|https://github.com/vaibhavCodian/velocart-cloud-oci.git|${GIT_REMOTE_URL}|g" \
      "${app_file}" | kubectl apply -f -
  done
fi

log_info "Waiting for microservice rollouts..."
kubectl rollout status deployment/storefront-ui -n "${K8S_NAMESPACE}" --timeout=180s
kubectl rollout status deployment/order-service -n "${K8S_NAMESPACE}" --timeout=180s
kubectl rollout status deployment/fulfillment-worker -n "${K8S_NAMESPACE}" --timeout=180s
kubectl rollout status deployment/internal-gateway-router -n "${K8S_NAMESPACE}" --timeout=180s

log_info "Waiting for OCI Internal Flexible Load Balancer Private IP assignment..."
OKE_ILB_IP=""
for attempt in {1..36}; do
  OKE_ILB_IP="$(kubectl get svc internal-gateway-ilb -n "${K8S_NAMESPACE}" -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)"
  if [[ -n "${OKE_ILB_IP}" ]]; then
    upsert_runtime_var "OKE_ILB_PRIVATE_IP" "${OKE_ILB_IP}"
    log_ok "OCI Internal Load Balancer active at Private VCN IP: ${OKE_ILB_IP}"
    break
  fi
  log_info "  Awaiting OCI LB provisioning (attempt ${attempt}/36)..."
  sleep 5
done

if [[ -z "${OKE_ILB_IP}" ]]; then
  log_err "Timed out waiting for OCI Internal LB IP. Inspect 'kubectl describe svc internal-gateway-ilb -n velocart'."
  exit 1
fi

log_ok "Step 04 complete. Next step: ./setup/05_kong_gateway_sync.sh"
