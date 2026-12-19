#!/usr/bin/env bash
# ==============================================================================
if [[ -f /etc/oci/config && ! -e "${HOME}/.oci/config" ]]; then mkdir -p "${HOME}/.oci" && ln -sf /etc/oci/config "${HOME}/.oci/config"; fi
export OCI_CONFIG_FILE="${OCI_CLI_CONFIG_FILE:-${HOME}/.oci/config}"
# 99_teardown.sh - Safe OCI Teardown (Releases OCI LoadBalancer & Block Volumes
#                  Before Running Terraform Destroy)
# ==============================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=00_env.sh
source "${SCRIPT_DIR}/00_env.sh"

log_warn "Initiating clean teardown of VeloCart OCI resources in tenancy '${OCI_TENANCY_NAME}'..."

if [[ -f "${KUBECONFIG}" ]]; then
  log_info "Deleting Kubernetes OCI Internal LoadBalancer & PVCs before VCN teardown..."
  kubectl delete svc internal-gateway-ilb -n "${K8S_NAMESPACE}" --ignore-not-found=true || true
  kubectl delete pvc --all -n "${K8S_NAMESPACE}" --ignore-not-found=true --wait=false || true
  kubectl delete namespace "${K8S_NAMESPACE}" --ignore-not-found=true --wait=false || true
  log_info "Waiting 25 seconds for OCI Cloud Controller Manager to release subnet attachments..."
  sleep 25
fi

if [[ -d "${TF_ENV_DIR}/.terraform" ]]; then
  pushd "${TF_ENV_DIR}" >/dev/null
  if [[ -f "terraform.tfvars" ]]; then
    terraform destroy -var-file="terraform.tfvars" -auto-approve
  else
    terraform destroy -auto-approve
  fi
  popd >/dev/null
fi

rm -f "${KUBECONFIG}"
log_ok "All VeloCart OCI compute, OKE, load balancer, and VCN resources destroyed cleanly."
