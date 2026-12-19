#!/usr/bin/env bash
# ==============================================================================
if [[ -f /etc/oci/config && ! -e "${HOME}/.oci/config" ]]; then mkdir -p "${HOME}/.oci" && ln -sf /etc/oci/config "${HOME}/.oci/config"; fi
export OCI_CONFIG_FILE="${OCI_CLI_CONFIG_FILE:-${HOME}/.oci/config}"
# 00_env.sh - Shared OCI Environment Configuration & Helper Functions
# OCI Account: vaibhavCodian | Username: vaibhavshukla.try@gmail.com
# ==============================================================================
set -euo pipefail

SETUP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export REPO_ROOT="$(cd "${SETUP_DIR}/.." && pwd)"
export RUNTIME_ENV_FILE="${SETUP_DIR}/.runtime.env"

# Core OCI Identity Metadata
export OCI_TENANCY_NAME="${OCI_TENANCY_NAME:-vaibhavCodian}"
export OCI_USERNAME="${OCI_USERNAME:-vaibhavshukla.try@gmail.com}"
export GITHUB_ACCOUNT="${GITHUB_ACCOUNT:-vaibhavCodian}"
export COMPARTMENT_NAME="${COMPARTMENT_NAME:-velocart-poc}"
export PROJECT_PREFIX="velocart"

# SSH Keypair & Kubeconfig Paths Managed Automatically
export SSH_PRIVATE_KEY_PATH="${SSH_PRIVATE_KEY_PATH:-${SETUP_DIR}/.oci_ssh_key}"
export SSH_PUBLIC_KEY_PATH="${SSH_PRIVATE_KEY_PATH}.pub"
export KUBECONFIG="${SETUP_DIR}/kubeconfig_oke"

# Smart Shape Selection: matches host CPU architecture in OCI Cloud Shell / VM
# so native Docker builds run at full speed with zero exec-format mismatches!
HOST_ARCH="$(uname -m)"
if [[ "${HOST_ARCH}" == "aarch64" || "${HOST_ARCH}" == "arm64" ]]; then
  DEFAULT_OKE_SHAPE="VM.Standard.E5.Flex"
  DEFAULT_GW_SHAPE="VM.Standard.E5.Flex"
else
  DEFAULT_OKE_SHAPE="VM.Standard.E4.Flex"
  DEFAULT_GW_SHAPE="VM.Standard.E4.Flex"
fi

export OKE_NODE_SHAPE="VM.Standard.E5.Flex"
export OKE_NODE_OCPUS="2"
export OKE_NODE_MEMORY_GBS="16"
export OKE_NODE_COUNT="1"

export KONG_VM_SHAPE="${KONG_VM_SHAPE:-${DEFAULT_GW_SHAPE}}"
export KONG_VM_OCPUS="${KONG_VM_OCPUS:-1}"
export KONG_VM_MEMORY_GBS="${KONG_VM_MEMORY_GBS:-4}"

export KUBERNETES_VERSION="${KUBERNETES_VERSION:-v1.31.1}"
export IMAGE_TAG="${IMAGE_TAG:-v1.0.0}"
export K8S_NAMESPACE="velocart"
export ARGOCD_NAMESPACE="argocd"
export TF_ENV_DIR="${REPO_ROOT}/infra/environments/poc"

# Load dynamically discovered runtime state if present
if [[ -f "${RUNTIME_ENV_FILE}" ]]; then
  # shellcheck disable=SC1090
  source "${RUNTIME_ENV_FILE}"
fi

CLR_CYAN="\033[1;36m"
CLR_GREEN="\033[1;32m"
CLR_YELLOW="\033[1;33m"
CLR_RED="\033[1;31m"
CLR_RESET="\033[0m"

log_info() { echo -e "${CLR_CYAN}[INFO]${CLR_RESET}  $*"; }
log_ok()   { echo -e "${CLR_GREEN}[OK]${CLR_RESET}    $*"; }
log_warn() { echo -e "${CLR_YELLOW}[WARN]${CLR_RESET}  $*"; }
log_err()  { echo -e "${CLR_RED}[ERROR]${CLR_RESET} $*" >&2; }

require_cmd() {
  local cmd="$1"
  if ! command -v "${cmd}" >/dev/null 2>&1; then
    log_err "Required CLI tool '${cmd}' is missing from PATH."
    exit 1
  fi
}

preflight_check() {
  for tool in oci terraform kubectl docker jq curl ssh scp; do
    require_cmd "${tool}"
  done
}

upsert_runtime_var() {
  local key="$1"
  local val="$2"
  touch "${RUNTIME_ENV_FILE}"
  grep -v "^export ${key}=" "${RUNTIME_ENV_FILE}" > "${RUNTIME_ENV_FILE}.tmp" || true
  mv "${RUNTIME_ENV_FILE}.tmp" "${RUNTIME_ENV_FILE}"
  printf 'export %s="%s"\n' "${key}" "${val}" >> "${RUNTIME_ENV_FILE}"
  export "${key}=${val}"
}
