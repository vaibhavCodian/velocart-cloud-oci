#!/usr/bin/env bash
# ==============================================================================
if [[ -f /etc/oci/config && ! -e "${HOME}/.oci/config" ]]; then mkdir -p "${HOME}/.oci" && ln -sf /etc/oci/config "${HOME}/.oci/config"; fi
export OCI_CONFIG_FILE="${OCI_CLI_CONFIG_FILE:-${HOME}/.oci/config}"
# 05_kong_gateway_sync.sh - Sync kong.yml to OCI DMZ VM, Open Host iptables,
#                           Reload Kong OSS DB-less & Verify E2E Health
# ==============================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=00_env.sh
source "${SCRIPT_DIR}/00_env.sh"

preflight_check

if [[ -z "${KONG_PUBLIC_IP:-}" || -z "${OKE_ILB_PRIVATE_IP:-}" ]]; then
  log_err "KONG_PUBLIC_IP or OKE_ILB_PRIVATE_IP missing. Ensure Steps 02 and 04 completed."
  exit 1
fi

RENDERED_KONG="${REPO_ROOT}/gateway/kong.rendered.yml"
sed "s|__OKE_ILB_PRIVATE_IP__|${OKE_ILB_PRIVATE_IP}|g" \
  "${REPO_ROOT}/gateway/kong.yml" > "${RENDERED_KONG}"

SSH_OPTS=(
  -i "${SSH_PRIVATE_KEY_PATH}"
  -o StrictHostKeyChecking=accept-new
  -o ConnectTimeout=12
)

log_info "Uploading rendered kong.yml (upstream -> ${OKE_ILB_PRIVATE_IP}:80) to ubuntu@${KONG_PUBLIC_IP}..."
scp "${SSH_OPTS[@]}" \
  "${RENDERED_KONG}" \
  "${REPO_ROOT}/gateway/docker-compose.yml" \
  "${REPO_ROOT}/gateway/bootstrap.sh" \
  "ubuntu@${KONG_PUBLIC_IP}:/tmp/"

log_info "Configuring OCI Ubuntu iptables, starting Docker & reloading Kong OSS 3.7..."
ssh "${SSH_OPTS[@]}" "ubuntu@${KONG_PUBLIC_IP}" \
  "sudo mkdir -p /opt/velocart-gateway && \
   sudo mv /tmp/kong.rendered.yml /opt/velocart-gateway/kong.yml && \
   sudo mv /tmp/docker-compose.yml /opt/velocart-gateway/docker-compose.yml && \
   sudo mv /tmp/bootstrap.sh /opt/velocart-gateway/bootstrap.sh && \
   sudo chmod +x /opt/velocart-gateway/bootstrap.sh && \
   sudo /opt/velocart-gateway/bootstrap.sh && \
   cd /opt/velocart-gateway && \
   sudo docker compose exec -T kong kong reload"

rm -f "${RENDERED_KONG}"

log_info "Probing full OCI 3-tier path via Kong Public IP (http://${KONG_PUBLIC_IP}/healthz)..."
for attempt in {1..18}; do
  if curl -fsS "http://${KONG_PUBLIC_IP}/healthz" >/dev/null 2>&1; then
    log_ok "OCI DMZ Kong (${KONG_PUBLIC_IP}) -> Internal LB (${OKE_ILB_PRIVATE_IP}) -> OKE FastAPI -> PG16 verified!"
    log_info "Live Storefront UI : http://${KONG_PUBLIC_IP}/"
    log_info "Live Catalog API   : http://${KONG_PUBLIC_IP}/api/v1/catalog"
    log_ok "Step 05 complete. Next step: ./setup/06_smoke_test_and_sim.sh"
    exit 0
  fi
  log_warn "Waiting for Kong -> OCI Internal LB warmup (attempt ${attempt}/18)..."
  sleep 5
done

log_err "End-to-end health probe timed out. Check VCN security lists and OKE pod logs."
exit 1
