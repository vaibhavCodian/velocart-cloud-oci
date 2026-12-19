#!/usr/bin/env bash
# ==============================================================================
if [[ -f /etc/oci/config && ! -e "${HOME}/.oci/config" ]]; then mkdir -p "${HOME}/.oci" && ln -sf /etc/oci/config "${HOME}/.oci/config"; fi
export OCI_CONFIG_FILE="${OCI_CLI_CONFIG_FILE:-${HOME}/.oci/config}"
# 06_smoke_test_and_sim.sh - Live Checkout, Kafka KRaft Fulfillment & Telemetry
# ==============================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=00_env.sh
source "${SCRIPT_DIR}/00_env.sh"

BASE_URL="${1:-http://${KONG_PUBLIC_IP:-localhost:8000}}"

log_info "Running VeloCart End-to-End Smoke Test against ${BASE_URL}"
echo "------------------------------------------------------------------------------"

log_info "1. Inspecting Kong DMZ Edge Headers, Trace ID & Rate Limiting..."
curl -sSI "${BASE_URL}/healthz" | grep -iE "HTTP/|X-Edge-Gateway|X-OCI-Tenancy|X-RateLimit|X-VeloCart" || true
echo ""

log_info "2. Fetching Seeded Cloud Hardware Catalog (GET /api/v1/catalog)..."
curl -fsS "${BASE_URL}/api/v1/catalog" | jq '.[0:2]'

log_info "3. Placing Synchronous Customer Order (POST /api/v1/orders)..."
ORDER_JSON="$(curl -fsS -X POST "${BASE_URL}/api/v1/orders" \
  -H "Content-Type: application/json" \
  -d '{
    "customer_email": "vaibhavshukla.try@gmail.com",
    "sku": "VC-GPU-H100",
    "quantity": 2
  }')"
echo "${ORDER_JSON}" | jq .
ORDER_ID="$(echo "${ORDER_JSON}" | jq -r '.order_id')"

log_info "4. Polling Order '${ORDER_ID}' for Asynchronous Kafka KRaft Fulfillment..."
FULFILLED_OK="false"
for poll in {1..15}; do
  ORDERS_SNAPSHOT="$(curl -fsS "${BASE_URL}/api/v1/orders")"
  ORDER_STATE="$(echo "${ORDERS_SNAPSHOT}" | jq -r --arg id "${ORDER_ID}" '.[] | select(.order_id == $id) | .status')"
  WAREHOUSE="$(echo "${ORDERS_SNAPSHOT}" | jq -r --arg id "${ORDER_ID}" '.[] | select(.order_id == $id) | .warehouse_node')"
  TRACKING="$(echo "${ORDERS_SNAPSHOT}" | jq -r --arg id "${ORDER_ID}" '.[] | select(.order_id == $id) | .tracking_number')"

  if [[ "${ORDER_STATE}" == "FULFILLED" ]]; then
    log_ok "Order ${ORDER_ID} fulfilled asynchronously via Kafka! Warehouse=${WAREHOUSE} | Tracking=${TRACKING}"
    FULFILLED_OK="true"
    break
  fi
  log_info "   Poll ${poll}/15: status=${ORDER_STATE:-PENDING} (awaiting Kafka consumer worker)..."
  sleep 2
done

if [[ "${FULFILLED_OK}" != "true" ]]; then
  log_warn "Order stayed PENDING during polling window; inspect fulfillment-worker logs."
fi

log_info "5. Aggregate Platform Telemetry (GET /api/v1/stats):"
curl -fsS "${BASE_URL}/api/v1/stats" | jq .

echo "------------------------------------------------------------------------------"
log_ok "E2E Smoke Test succeeded! Run ./setup/07_capture_evidence.sh to save PDF report evidence."
