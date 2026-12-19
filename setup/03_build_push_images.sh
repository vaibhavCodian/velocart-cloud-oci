#!/usr/bin/env bash
# ==============================================================================
if [[ -f /etc/oci/config && ! -e "${HOME}/.oci/config" ]]; then mkdir -p "${HOME}/.oci" && ln -sf /etc/oci/config "${HOME}/.oci/config"; fi
export OCI_CONFIG_FILE="${OCI_CLI_CONFIG_FILE:-${HOME}/.oci/config}"
# 03_build_push_images.sh - Build & Push Images to OCI Container Registry (OCIR)
# Auto-matches linux/amd64 vs linux/arm64 to OKE_NODE_SHAPE!
# ==============================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=00_env.sh
source "${SCRIPT_DIR}/00_env.sh"

preflight_check

if [[ -z "${OCIR_HOST:-}" || -z "${OCIR_NAMESPACE:-}" || -z "${OCI_LOGIN_NAME:-}" ]]; then
  log_err "OCIR metadata missing. Run ./setup/01_oci_bootstrap.sh first."
  exit 1
fi

if [[ -z "${OCIR_AUTH_TOKEN:-}" ]]; then
  log_err "OCIR_AUTH_TOKEN is empty. Export OCIR_AUTH_TOKEN='<your-oci-auth-token>' and re-run."
  exit 1
fi

# Match target image platform to OKE worker node CPU architecture
if [[ "${OKE_NODE_SHAPE}" == *".A1."* || "${OKE_NODE_SHAPE}" == *".A2."* ]]; then
  TARGET_PLATFORM="linux/arm64"
else
  TARGET_PLATFORM="linux/amd64"
fi
log_info "Target OKE shape is '${OKE_NODE_SHAPE}' -> building images for '${TARGET_PLATFORM}'."

OCIR_DOCKER_USER="${OCIR_NAMESPACE}/${OCI_LOGIN_NAME}"
log_info "Logging Docker into ${OCIR_HOST} as '${OCIR_DOCKER_USER}'..."
echo "${OCIR_AUTH_TOKEN}" | docker login "${OCIR_HOST}" -u "${OCIR_DOCKER_USER}" --password-stdin

SERVICES=(
  "storefront-ui"
  "order-service"
  "fulfillment-worker"
  "traffic-sim"
)

for svc in "${SERVICES[@]}"; do
  IMAGE_URI="${OCIR_HOST}/${OCIR_NAMESPACE}/velocart/${svc}:${IMAGE_TAG}"
  log_info "Building ${svc} (${TARGET_PLATFORM}) -> ${IMAGE_URI}..."
  docker build --platform "${TARGET_PLATFORM}" \
    -t "${IMAGE_URI}" \
    "${REPO_ROOT}/app/${svc}"

  log_info "Pushing ${IMAGE_URI}..."
  docker push "${IMAGE_URI}"
  log_ok "Published ${IMAGE_URI}"

  MANIFEST="${REPO_ROOT}/gitops/workloads/${svc}/deployment.yaml"
  if [[ -f "${MANIFEST}" ]]; then
    sed -i.bak "s|image: .*velocart/${svc}:.*|image: ${IMAGE_URI}|g" "${MANIFEST}"
    rm -f "${MANIFEST}.bak"
  fi
done

log_ok "Step 03 complete. All 4 images pushed to OCIR and GitOps manifests updated."
log_info "Next step: ./setup/04_argocd_gitops.sh"
