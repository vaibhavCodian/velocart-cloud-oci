"""
VeloCart Synthetic Traffic Scaffold (traffic-sim)
Dispatches realistic e-commerce checkout payloads in 'steady' or 'burst' mode
to exercise Kong routing, FastAPI HPA scaling, and Kafka consumer throughput.
"""

import logging
import os
import random
import signal
import time

import requests

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] traffic-sim: %(message)s",
)
logger = logging.getLogger("velocart.traffic_sim")

TARGET_BASE_URL = os.getenv("TARGET_BASE_URL", "http://internal-gateway-ilb").rstrip("/")
SIM_MODE = os.getenv("SIM_MODE", "steady")
INTERVAL_SECONDS = float(os.getenv("INTERVAL_SECONDS", "6.0"))

SKUS = ["VC-GPU-H100", "VC-NVME-64T", "VC-EDGE-RTR", "VC-K8S-BLADE"]
CUSTOMERS = [
    "vaibhavshukla.try@gmail.com",
    "cloud-ops@acme-enterprise.io",
    "sre-platform@fintech-mesh.com",
    "gitops-team@hybridcloud.org",
]

running = True


def stop_handler(_signum, _frame):
    global running
    running = False


def main() -> None:
    signal.signal(signal.SIGTERM, stop_handler)
    signal.signal(signal.SIGINT, stop_handler)

    session = requests.Session()
    logger.info("Traffic scaffold active -> target=%s | mode=%s", TARGET_BASE_URL, SIM_MODE)

    cycle = 0
    while running:
        cycle += 1
        batch_count = 6 if SIM_MODE == "burst" else 1

        for _ in range(batch_count):
            sku = random.choice(SKUS)
            qty = random.randint(1, 3)
            customer = random.choice(CUSTOMERS)

            try:
                t0 = time.perf_counter()
                resp = session.post(
                    f"{TARGET_BASE_URL}/api/v1/orders",
                    json={"customer_email": customer, "sku": sku, "quantity": qty},
                    timeout=6,
                )
                latency_ms = (time.perf_counter() - t0) * 1000.0
                edge_hdr = resp.headers.get("X-Edge-Gateway", "oci-internal-ilb")
                if resp.status_code == 201:
                    body = resp.json()
                    logger.info(
                        "Order %s | SKU=%s x%d | %.1fms | via=%s | pod=%s",
                        body["order_id"][:8],
                        sku,
                        qty,
                        latency_ms,
                        edge_hdr,
                        body.get("created_by_pod", "n/a"),
                    )
                else:
                    logger.warning("HTTP %d from %s: %s", resp.status_code, TARGET_BASE_URL, resp.text)
            except requests.RequestException as exc:
                logger.warning("Upstream warming up (%s): %s", TARGET_BASE_URL, exc)

        if cycle % 5 == 0:
            try:
                stats = session.get(f"{TARGET_BASE_URL}/api/v1/stats", timeout=4).json()
                logger.info(
                    "Platform Snapshot -> Total=%s | Pending=%s | Fulfilled=%s | Revenue=$%.2f",
                    stats.get("total_orders"),
                    stats.get("pending_orders"),
                    stats.get("fulfilled_orders"),
                    float(stats.get("gross_revenue", 0.0)),
                )
            except requests.RequestException:
                pass

        time.sleep(0.4 if SIM_MODE == "burst" else INTERVAL_SECONDS)


if __name__ == "__main__":
    main()
