#!/usr/bin/env bash
# ==============================================================================
if [[ -f /etc/oci/config && ! -e "${HOME}/.oci/config" ]]; then mkdir -p "${HOME}/.oci" && ln -sf /etc/oci/config "${HOME}/.oci/config"; fi
export OCI_CONFIG_FILE="${OCI_CLI_CONFIG_FILE:-${HOME}/.oci/config}"
# 02_terraform_apply.sh - Provision OCI VCN, OKE Basic Cluster & Kong DMZ VM
# Supports BOTH OCI Cloud Shell (SecurityToken) and Local Workstation (ApiKey)
# ==============================================================================
set -euo pipefail

# Force Terraform oracle/oci SDK to ignore Code Editor OBO env vars and use explicit ApiKey
unset OCI_AUTH TF_VAR_config_file_profile
export OCI_CONFIG_FILE="${HOME}/.oci/config"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=00_env.sh
source "${SCRIPT_DIR}/00_env.sh"

preflight_check

if [[ -z "${OCI_COMPARTMENT_OCID:-}" ]]; then
  log_err "OCI_COMPARTMENT_OCID not set. Run ./setup/01_oci_bootstrap.sh first."
  exit 1
fi

# Detect OCI authentication mode (Cloud Shell SecurityToken vs Standard ApiKey)
OCI_AUTH_MODE="SecurityToken"
OCI_CONFIG_PROFILE="${OCI_CLI_PROFILE:-DEFAULT}"
if [[ "${OCI_CLI_AUTH:-}" =~ ^(security_token|instance_obo_user)$ ]]; then
  OCI_AUTH_MODE="SecurityToken"
  log_info "Detected OCI Cloud Shell SecurityToken authentication (Profile: ${OCI_CONFIG_PROFILE})."
else
  log_info "Using OCI config file ApiKey authentication (Profile: ${OCI_CONFIG_PROFILE})."
fi

pushd "${TF_ENV_DIR}" >/dev/null

log_info "Initializing Terraform (oracle/oci provider)..."
terraform init -upgrade

log_info "Validating OCI Terraform modules..."
terraform validate

cat <<TFVARS_EOF > terraform.tfvars
tenancy_ocid        = "${OCI_TENANCY_OCID}"
compartment_ocid    = "${OCI_COMPARTMENT_OCID}"
region              = "${OCI_REGION}"
oci_auth_mode       = "${OCI_AUTH_MODE}"
oci_config_profile  = "${OCI_CONFIG_PROFILE}"
name_prefix         = "${PROJECT_PREFIX}"
ssh_public_key_path = "${SSH_PUBLIC_KEY_PATH}"
kubernetes_version  = "${KUBERNETES_VERSION}"
oke_node_shape      = "${OKE_NODE_SHAPE}"
oke_node_ocpus      = ${OKE_NODE_OCPUS}
oke_node_memory_gbs = ${OKE_NODE_MEMORY_GBS}
oke_node_count      = ${OKE_NODE_COUNT}
kong_vm_shape       = "${KONG_VM_SHAPE}"
kong_vm_ocpus       = ${KONG_VM_OCPUS}
kong_vm_memory_gbs  = ${KONG_VM_MEMORY_GBS}
TFVARS_EOF

log_info "Generating Terraform execution plan..."
terraform plan -var-file="terraform.tfvars" -out="velocart_oci.tfplan"

log_info "Applying Terraform plan (OKE Basic Cluster + Node Pool takes ~8-11 minutes)..."
terraform apply -auto-approve "velocart_oci.tfplan"
rm -f "velocart_oci.tfplan"

KONG_PUBLIC_IP="$(terraform output -raw kong_gateway_public_ip)"
KONG_PRIVATE_IP="$(terraform output -raw kong_gateway_private_ip)"
OKE_CLUSTER_ID="$(terraform output -raw oke_cluster_id)"
PRIVATE_LB_SUBNET_ID="$(terraform output -raw private_lb_subnet_id)"

popd >/dev/null

upsert_runtime_var "KONG_PUBLIC_IP" "${KONG_PUBLIC_IP}"
upsert_runtime_var "KONG_PRIVATE_IP" "${KONG_PRIVATE_IP}"
upsert_runtime_var "OKE_CLUSTER_ID" "${OKE_CLUSTER_ID}"
upsert_runtime_var "PRIVATE_LB_SUBNET_ID" "${PRIVATE_LB_SUBNET_ID}"

log_ok "OCI Infrastructure Provisioned!"
log_info "  Kong DMZ Public IP     : ${KONG_PUBLIC_IP}"
log_info "  Kong DMZ Private IP    : ${KONG_PRIVATE_IP}"
log_info "  OKE Basic Cluster OCID : ${OKE_CLUSTER_ID}"
log_info "  Internal LB Subnet     : ${PRIVATE_LB_SUBNET_ID}"
log_ok "Step 02 complete. Next step: ./setup/03_build_push_images.sh"
