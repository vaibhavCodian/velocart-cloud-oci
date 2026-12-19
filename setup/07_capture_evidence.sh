#!/usr/bin/env bash
# ==============================================================================
if [[ -f /etc/oci/config && ! -e "${HOME}/.oci/config" ]]; then mkdir -p "${HOME}/.oci" && ln -sf /etc/oci/config "${HOME}/.oci/config"; fi
export OCI_CONFIG_FILE="${OCI_CLI_CONFIG_FILE:-${HOME}/.oci/config}"
# 07_capture_evidence.sh - Capture Live OCI & OKE Proof for Vultr PDF Report
# ==============================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=00_env.sh
source "${SCRIPT_DIR}/00_env.sh"

EVIDENCE_FILE="${REPO_ROOT}/docs/evidence_snapshot.txt"
BASE_URL="http://${KONG_PUBLIC_IP:-localhost:8000}"

log_info "Saving live OCI architecture evidence -> ${EVIDENCE_FILE}"

{
  echo "=============================================================================="
  echo " VeloCart Cloud POC (OCI Edition) - Technical Assessment Evidence Snapshot"
  echo " OCI Tenancy    : ${OCI_TENANCY_NAME} (${OCI_TENANCY_OCID:-local})"
  echo " OCI User       : ${OCI_USERNAME}"
  echo " OCI Region     : ${OCI_REGION:-local}"
  echo " Captured At    : $(date -u +"%Y-%m-%dT%H:%M:%SZ")"
  echo "=============================================================================="
  echo ""
  echo ">>> 1. KONG DMZ API GATEWAY RESPONSE HEADERS (${BASE_URL}/healthz)"
  curl -sSI "${BASE_URL}/healthz" || true
  echo ""
  echo ">>> 2. PLATFORM KPI TELEMETRY & FULFILLED ORDERS"
  curl -fsS "${BASE_URL}/api/v1/stats" | jq . || true
  curl -fsS "${BASE_URL}/api/v1/orders" | jq '.[0:3]' || true
  echo ""
  echo ">>> 3. OKE PRIVATE WORKER NODES (VERIFY ZERO PUBLIC EXTERNAL IPS)"
  kubectl get nodes -o wide || true
  echo ""
  echo ">>> 4. VELOCART PODS, OCI INTERNAL LB, PVC BLOCK VOLUMES, HPA & PDB"
  kubectl get pods,svc,pvc,hpa,pdb -n "${K8S_NAMESPACE}" -o wide || true
  echo ""
  echo ">>> 5. ARGO CD GITOPS APPLICATIONS"
  kubectl get applications -n "${ARGOCD_NAMESPACE}" || true
  echo ""
  echo ">>> 6. APACHE KAFKA KRAFT CONSUMER GROUP OFFSET & LAG"
  kubectl exec -n "${K8S_NAMESPACE}" kafka-broker-0 -- \
    /opt/kafka/bin/kafka-consumer-groups.sh \
    --bootstrap-server localhost:9092 \
    --describe --group velocart-fulfillment-cg || true
} > "${EVIDENCE_FILE}"

log_ok "Evidence snapshot written to ${EVIDENCE_FILE}."
