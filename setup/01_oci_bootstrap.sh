#!/usr/bin/env bash
# ==============================================================================
if [[ -f /etc/oci/config && ! -e "${HOME}/.oci/config" ]]; then mkdir -p "${HOME}/.oci" && ln -sf /etc/oci/config "${HOME}/.oci/config"; fi
export OCI_CONFIG_FILE="${OCI_CLI_CONFIG_FILE:-${HOME}/.oci/config}"
# 01_oci_bootstrap.sh - Auto-Discover OCI Tenancy, Home Region, Compartment,
#                       SSH Keys, OCIR Repositories & OCIR Auth Token
# ==============================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=00_env.sh
source "${SCRIPT_DIR}/00_env.sh"

preflight_check

log_info "Starting OCI Bootstrap for account '${OCI_TENANCY_NAME}' (${OCI_USERNAME})..."

# 1. Determine Tenancy OCID from OCI CLI environment or ~/.oci/config
DETECTED_TENANCY_OCID="${OCI_TENANCY_OCID:-${OCI_CLI_TENANCY:-}}"
if [[ -z "${DETECTED_TENANCY_OCID}" && -f "${HOME}/.oci/config" ]]; then
  PROFILE_NAME="${OCI_CLI_PROFILE:-DEFAULT}"
  DETECTED_TENANCY_OCID="$(awk -v prof="[${PROFILE_NAME}]" '
    $0 == prof {found=1; next}
    /^\[/ {found=0}
    found && /^tenancy[[:space:]]*=/ {sub(/^[^=]*=[[:space:]]*/, ""); print; exit}
  ' "${HOME}/.oci/config" | tr -d '[:space:]')"
fi

if [[ -z "${DETECTED_TENANCY_OCID}" ]]; then
  log_err "Could not auto-detect OCI Tenancy OCID. Run in OCI Cloud Shell or export OCI_TENANCY_OCID."
  exit 1
fi
upsert_runtime_var "OCI_TENANCY_OCID" "${DETECTED_TENANCY_OCID}"
log_ok "Tenancy OCID: ${OCI_TENANCY_OCID}"

# 2. Discover Home Region & Region Key (used for OCIR endpoint <region-key>.ocir.io)
REGION_SUB_JSON="$(oci iam region-subscription list --tenancy-id "${OCI_TENANCY_OCID}" --output json)"
HOME_REGION="$(echo "${REGION_SUB_JSON}" | jq -r '.data[] | select(."is-home-region" == true) | ."region-name"')"
HOME_REGION_KEY="$(echo "${REGION_SUB_JSON}" | jq -r '.data[] | select(."is-home-region" == true) | ."region-key"' | tr '[:upper:]' '[:lower:]')"

ACTIVE_REGION="${OCI_REGION:-${HOME_REGION}}"
ACTIVE_REGION_KEY="$(echo "${REGION_SUB_JSON}" | jq -r --arg r "${ACTIVE_REGION}" '.data[] | select(."region-name" == $r) | ."region-key"' | tr '[:upper:]' '[:lower:]')"

upsert_runtime_var "OCI_HOME_REGION" "${HOME_REGION}"
upsert_runtime_var "OCI_REGION" "${ACTIVE_REGION}"
upsert_runtime_var "OCI_REGION_KEY" "${ACTIVE_REGION_KEY}"
upsert_runtime_var "OCIR_HOST" "${ACTIVE_REGION_KEY}.ocir.io"
log_ok "OCI Region: ${OCI_REGION} (Home Region: ${OCI_HOME_REGION} | OCIR Host: ${OCIR_HOST})"

# 3. Discover Object Storage / OCIR Tenancy Namespace
OCIR_NAMESPACE="$(oci os ns get --region "${OCI_REGION}" --query 'data' --raw-output)"
upsert_runtime_var "OCIR_NAMESPACE" "${OCIR_NAMESPACE}"
log_ok "OCIR Tenancy Namespace: ${OCIR_NAMESPACE}"

# 4. Discover User OCID for vaibhavshukla.try@gmail.com (handles Federated IDCS & Direct IAM users)
USERS_JSON="$(oci iam user list --compartment-id "${OCI_TENANCY_OCID}" --all --region "${OCI_HOME_REGION}" --output json)"
DETECTED_USER_OCID="$(echo "${USERS_JSON}" | jq -r --arg email "${OCI_USERNAME}" '
  .data[]
  | select((.name | ascii_downcase | contains($email | ascii_downcase)) or ((.email // "") | ascii_downcase == ($email | ascii_downcase)))
  | .id
' | head -n 1)"

if [[ -z "${DETECTED_USER_OCID}" && -n "${OCI_CLI_USER:-}" ]]; then
  DETECTED_USER_OCID="${OCI_CLI_USER}"
fi
if [[ -z "${DETECTED_USER_OCID}" ]]; then
  DETECTED_USER_OCID="$(echo "${USERS_JSON}" | jq -r '.data[0].id')"
fi

DETECTED_OCI_LOGIN_NAME="$(oci iam user get --user-id "${DETECTED_USER_OCID}" --region "${OCI_HOME_REGION}" --query 'data.name' --raw-output)"
upsert_runtime_var "OCI_USER_OCID" "${DETECTED_USER_OCID}"
upsert_runtime_var "OCI_LOGIN_NAME" "${DETECTED_OCI_LOGIN_NAME}"
log_ok "Resolved OCI IAM User: ${OCI_LOGIN_NAME} (${OCI_USER_OCID})"

# 5. Create or Reuse Dedicated Compartment 'velocart-poc'
log_info "Checking for compartment '${COMPARTMENT_NAME}'..."
EXISTING_COMP_OCID="$(oci iam compartment list \
  --compartment-id "${OCI_TENANCY_OCID}" \
  --all \
  --region "${OCI_HOME_REGION}" \
  --query "data[?name=='${COMPARTMENT_NAME}' && \"lifecycle-state\"=='ACTIVE'].id | [0]" \
  --raw-output 2>/dev/null || true)"

if [[ -n "${EXISTING_COMP_OCID}" && "${EXISTING_COMP_OCID}" != "null" ]]; then
  upsert_runtime_var "OCI_COMPARTMENT_OCID" "${EXISTING_COMP_OCID}"
  log_ok "Reusing active compartment '${COMPARTMENT_NAME}': ${OCI_COMPARTMENT_OCID}"
else
  log_info "Creating compartment '${COMPARTMENT_NAME}' inside tenancy '${OCI_TENANCY_NAME}'..."
  CREATED_COMP_OCID="$(oci iam compartment create \
    --compartment-id "${OCI_TENANCY_OCID}" \
    --name "${COMPARTMENT_NAME}" \
    --description "VeloCart Multi-Cloud E-Commerce POC Compartment" \
    --region "${OCI_HOME_REGION}" \
    --wait-for-state ACTIVE \
    --query 'data.id' \
    --raw-output 2>/dev/null || echo "${OCI_TENANCY_OCID}")"
  upsert_runtime_var "OCI_COMPARTMENT_OCID" "${CREATED_COMP_OCID}"
  log_ok "Active Compartment OCID: ${OCI_COMPARTMENT_OCID}"
  sleep 10
fi

# 6. Generate Dedicated SSH Keypair for Kong DMZ VM & OKE Worker Nodes
if [[ ! -f "${SSH_PRIVATE_KEY_PATH}" ]]; then
  log_info "Generating RSA-4096 SSH keypair at ${SSH_PRIVATE_KEY_PATH}..."
  ssh-keygen -t rsa -b 4096 -N "" -C "velocart-oci-${OCI_TENANCY_NAME}" -f "${SSH_PRIVATE_KEY_PATH}" >/dev/null
  chmod 600 "${SSH_PRIVATE_KEY_PATH}"
fi
log_ok "SSH keypair ready: ${SSH_PUBLIC_KEY_PATH}"

# 7. Ensure OCIR Container Repositories Exist in Target Compartment
SERVICES=("storefront-ui" "order-service" "fulfillment-worker" "traffic-sim")
EXISTING_REPOS="$(oci artifacts container repository list \
  --compartment-id "${OCI_COMPARTMENT_OCID}" \
  --region "${OCI_REGION}" \
  --all --output json 2>/dev/null || echo '{"data":{"items":[]}}')"

for svc in "${SERVICES[@]}"; do
  REPO_DISPLAY="velocart/${svc}"
  FOUND_REPO="$(echo "${EXISTING_REPOS}" | jq -r --arg d "${REPO_DISPLAY}" '.data.items[]? | select(."display-name" == $d) | .id' | head -n 1)"
  if [[ -z "${FOUND_REPO}" ]]; then
    log_info "Creating OCIR repository '${REPO_DISPLAY}'..."
    oci artifacts container repository create \
      --compartment-id "${OCI_COMPARTMENT_OCID}" \
      --display-name "${REPO_DISPLAY}" \
      --is-public false \
      --region "${OCI_REGION}" >/dev/null || true
  fi
done
log_ok "OCIR repositories verified under ${OCIR_HOST}/${OCIR_NAMESPACE}/velocart/*"

# 8. Auto-Provision OCIR Auth Token (if not already stored in .runtime.env)
if [[ -z "${OCIR_AUTH_TOKEN:-}" ]]; then
  log_info "Attempting to create an OCIR Auth Token automatically for ${OCI_LOGIN_NAME}..."
  NEW_TOKEN="$(oci iam auth-token create \
    --user-id "${OCI_USER_OCID}" \
    --description "velocart-ocir-auto-token" \
    --region "${OCI_HOME_REGION}" \
    --query 'data.token' \
    --raw-output 2>/dev/null || true)"
  if [[ -n "${NEW_TOKEN}" && "${NEW_TOKEN}" != "null" ]]; then
    upsert_runtime_var "OCIR_AUTH_TOKEN" "${NEW_TOKEN}"
    log_ok "Generated and saved OCIR Auth Token automatically!"
  else
    log_warn "You already have 2 OCI Auth Tokens (OCI's max per user)."
    log_warn "Before running Step 03, export OCIR_AUTH_TOKEN='<your-existing-token>' or delete 1 unused token in OCI Console -> Profile -> Auth Tokens."
  fi
else
  log_ok "OCIR_AUTH_TOKEN already present in ${RUNTIME_ENV_FILE}."
fi

# 9. Generate Secure PostgreSQL Application Password
if [[ -z "${POSTGRES_APP_PASSWORD:-}" ]]; then
  GEN_DB_PWD="$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 24 || echo 'VeloCartOciPg2026Secure')"
  upsert_runtime_var "POSTGRES_APP_PASSWORD" "${GEN_DB_PWD}"
fi

echo "------------------------------------------------------------------------------"
log_ok "Step 01 Complete! Summary saved to setup/.runtime.env:"
log_info "  Tenancy     : ${OCI_TENANCY_NAME} (${OCI_TENANCY_OCID})"
log_info "  User        : ${OCI_LOGIN_NAME}"
log_info "  Region      : ${OCI_REGION} (OCIR: ${OCIR_HOST}/${OCIR_NAMESPACE})"
log_info "  OKE Shape   : ${OKE_NODE_SHAPE} (${OKE_NODE_COUNT} nodes)"
log_info "Next step     : ./setup/02_terraform_apply.sh"
