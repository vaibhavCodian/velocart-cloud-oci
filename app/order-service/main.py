"""
VeloCart Order Service (Synchronous REST Application Tier)
- Persists orders into PostgreSQL 16 with status='PENDING'
- Publishes OrderCreated events onto Apache Kafka topic 'supplychain.orders'
- Exposes /healthz, /readyz, /metrics, /api/v1/catalog, /api/v1/orders, /api/v1/stats
"""

from contextlib import asynccontextmanager
from datetime import datetime, timezone
import json
import logging
import os
import socket
import time
import uuid
from typing import List, Optional

from fastapi import FastAPI, HTTPException, Request, Response
from kafka import KafkaProducer
from kafka.errors import KafkaError
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Histogram, generate_latest
from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool
from pydantic import BaseModel, Field

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] order-service: %(message)s",
)
logger = logging.getLogger("velocart.order_service")

DATABASE_URL = os.getenv(
    "DATABASE_URL",
    "postgresql://velocart_app:velocart_local_pwd@localhost:5432/velocart_db",
)
KAFKA_BOOTSTRAP_SERVERS = os.getenv("KAFKA_BOOTSTRAP_SERVERS", "kafka-broker:9092")
KAFKA_ORDER_TOPIC = os.getenv("KAFKA_ORDER_TOPIC", "supplychain.orders")
CLOUD_PROVIDER_TAG = os.getenv("CLOUD_PROVIDER_TAG", "oci-oke-vaibhavCodian")
POD_HOSTNAME = socket.gethostname()

ORDERS_CREATED_TOTAL = Counter(
    "velocart_orders_created_total",
    "Total customer orders persisted by VeloCart Order Service",
    ["sku"],
)
ORDER_CHECKOUT_SECONDS = Histogram(
    "velocart_order_checkout_seconds",
    "End-to-end synchronous PostgreSQL commit and Kafka publish latency",
)

db_pool: Optional[ConnectionPool] = None
kafka_producer: Optional[KafkaProducer] = None

SCHEMA_BOOTSTRAP_SQL = """
CREATE TABLE IF NOT EXISTS catalog_items (
    sku VARCHAR(32) PRIMARY KEY,
    name VARCHAR(120) NOT NULL,
    description TEXT NOT NULL,
    unit_price NUMERIC(10, 2) NOT NULL,
    stock_qty INTEGER NOT NULL DEFAULT 100
);

CREATE TABLE IF NOT EXISTS orders (
    order_id VARCHAR(36) PRIMARY KEY,
    customer_email VARCHAR(160) NOT NULL,
    sku VARCHAR(32) NOT NULL REFERENCES catalog_items(sku),
    quantity INTEGER NOT NULL CHECK (quantity > 0),
    total_amount NUMERIC(12, 2) NOT NULL,
    status VARCHAR(24) NOT NULL DEFAULT 'PENDING',
    trace_id VARCHAR(64),
    created_by_pod VARCHAR(120),
    warehouse_node VARCHAR(64),
    tracking_number VARCHAR(64),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS order_events (
    event_id BIGSERIAL PRIMARY KEY,
    order_id VARCHAR(36) NOT NULL,
    event_type VARCHAR(48) NOT NULL,
    payload JSONB NOT NULL,
    recorded_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
"""

SEED_CATALOG = [
    (
        "VC-GPU-H100",
        "Bare-Metal AI Tensor Node",
        "8x NVLink Tensor Core GPU compute blade for distributed LLM training & inference",
        2450.00,
        250,
    ),
    (
        "VC-NVME-64T",
        "Enterprise NVMe Flash Array",
        "64TB PCIe Gen5 ultra-low-latency block storage shelf with dual active controllers",
        890.00,
        400,
    ),
    (
        "VC-EDGE-RTR",
        "100GbE Anycast BGP Edge Router",
        "1U programmable multi-cloud DMZ transit router with line-rate TLS offload",
        620.00,
        320,
    ),
    (
        "VC-K8S-BLADE",
        "High-Frequency Compute Blade",
        "64-Core cloud-native worker node optimized for high-density Kubernetes pods",
        1180.00,
        500,
    ),
]


def init_database(pool: ConnectionPool) -> None:
    """Ensure relational tables exist and seed initial cloud hardware SKUs."""
    with pool.connection() as conn:
        with conn.cursor() as cur:
            cur.execute(SCHEMA_BOOTSTRAP_SQL)
            for sku, name, desc, price, qty in SEED_CATALOG:
                cur.execute(
                    """
                    INSERT INTO catalog_items (sku, name, description, unit_price, stock_qty)
                    VALUES (%s, %s, %s, %s, %s)
                    ON CONFLICT (sku) DO NOTHING;
                    """,
                    (sku, name, desc, price, qty),
                )
        conn.commit()
    logger.info("Verified PostgreSQL 16 schema and seeded VeloCart hardware catalog.")


def get_kafka_producer() -> Optional[KafkaProducer]:
    """Return shared KafkaProducer instance or initialize lazily."""
    global kafka_producer
    if kafka_producer is not None:
        return kafka_producer
    try:
        kafka_producer = KafkaProducer(
            bootstrap_servers=[s.strip() for s in KAFKA_BOOTSTRAP_SERVERS.split(",")],
            value_serializer=lambda v: json.dumps(v).encode("utf-8"),
            key_serializer=lambda k: k.encode("utf-8"),
            acks="all",
            retries=3,
            linger_ms=5,
            request_timeout_ms=4000,
            api_version_auto_timeout_ms=3000,
        )
        logger.info("KafkaProducer connected to %s", KAFKA_BOOTSTRAP_SERVERS)
    except KafkaError as exc:
        logger.warning("Kafka broker warming up (%s); outbox sweeper ensures consistency.", exc)
        kafka_producer = None
    return kafka_producer


@asynccontextmanager
async def lifespan(_app: FastAPI):
    global db_pool
    if os.getenv("SKIP_EXTERNAL_CONNECTIONS") != "1":
        for attempt in range(1, 16):
            try:
                db_pool = ConnectionPool(
                    conninfo=DATABASE_URL,
                    min_size=2,
                    max_size=12,
                    kwargs={"row_factory": dict_row},
                )
                init_database(db_pool)
                break
            except Exception as exc:
                logger.warning("Waiting for PostgreSQL connection (attempt %d/15): %s", attempt, exc)
                time.sleep(2)
        get_kafka_producer()
    yield
    if kafka_producer is not None:
        kafka_producer.close()
    if db_pool is not None:
        db_pool.close()


app = FastAPI(
    title="VeloCart Order Service API",
    version="1.0.0",
    lifespan=lifespan,
)


class CreateOrderRequest(BaseModel):
    customer_email: str = Field(..., min_length=5, max_length=160)
    sku: str = Field(..., min_length=3, max_length=32)
    quantity: int = Field(default=1, ge=1, le=50)


class OrderResponse(BaseModel):
    order_id: str
    customer_email: str
    sku: str
    quantity: int
    total_amount: float
    status: str
    trace_id: Optional[str] = None
    created_by_pod: Optional[str] = None
    warehouse_node: Optional[str] = None
    tracking_number: Optional[str] = None
    created_at: datetime


@app.get("/healthz")
def healthz():
    return {
        "status": "healthy",
        "service": "order-service",
        "pod": POD_HOSTNAME,
        "oci_tenancy": "vaibhavCodian",
        "cloud_runtime": CLOUD_PROVIDER_TAG,
    }


@app.get("/readyz")
def readyz():
    if db_pool is None:
        raise HTTPException(status_code=503, detail="Database pool not initialized")
    try:
        with db_pool.connection() as conn:
            with conn.cursor() as cur:
                cur.execute("SELECT 1 AS ok;")
                cur.fetchone()
    except Exception as exc:
        raise HTTPException(status_code=503, detail=f"PostgreSQL readiness failed: {exc}") from exc
    return {"status": "ready", "pod": POD_HOSTNAME}


@app.get("/metrics")
def metrics():
    return Response(content=generate_latest(), media_type=CONTENT_TYPE_LATEST)


@app.get("/api/v1/catalog")
def list_catalog():
    if db_pool is None:
        raise HTTPException(status_code=503, detail="Database unavailable")
    with db_pool.connection() as conn:
        with conn.cursor() as cur:
            cur.execute(
                "SELECT sku, name, description, unit_price::FLOAT AS unit_price, stock_qty "
                "FROM catalog_items ORDER BY sku;"
            )
            return cur.fetchall()


@app.post("/api/v1/orders", response_model=OrderResponse, status_code=201)
def create_order(payload: CreateOrderRequest, request: Request):
    if db_pool is None:
        raise HTTPException(status_code=503, detail="Database unavailable")

    t0 = time.perf_counter()
    order_id = str(uuid.uuid4())
    trace_id = request.headers.get("x-velocart-trace-id", str(uuid.uuid4()))

    with db_pool.connection() as conn:
        with conn.cursor() as cur:
            cur.execute(
                "SELECT sku, unit_price::FLOAT AS unit_price, stock_qty "
                "FROM catalog_items WHERE sku = %s;",
                (payload.sku,),
            )
            item = cur.fetchone()
            if not item:
                raise HTTPException(status_code=404, detail=f"SKU '{payload.sku}' not found")

            total_amount = round(float(item["unit_price"]) * payload.quantity, 2)
            now_utc = datetime.now(timezone.utc)

            cur.execute(
                """
                INSERT INTO orders (
                    order_id, customer_email, sku, quantity, total_amount,
                    status, trace_id, created_by_pod, created_at, updated_at
                )
                VALUES (%s, %s, %s, %s, %s, 'PENDING', %s, %s, %s, %s)
                RETURNING order_id, customer_email, sku, quantity,
                          total_amount::FLOAT AS total_amount, status, trace_id,
                          created_by_pod, warehouse_node, tracking_number, created_at;
                """,
                (
                    order_id,
                    payload.customer_email,
                    payload.sku,
                    payload.quantity,
                    total_amount,
                    trace_id,
                    POD_HOSTNAME,
                    now_utc,
                    now_utc,
                ),
            )
            created_row = cur.fetchone()

            event_doc = {
                "event_type": "OrderCreated",
                "order_id": order_id,
                "customer_email": payload.customer_email,
                "sku": payload.sku,
                "quantity": payload.quantity,
                "total_amount": total_amount,
                "trace_id": trace_id,
                "emitted_at": now_utc.isoformat(),
            }
            cur.execute(
                "INSERT INTO order_events (order_id, event_type, payload) VALUES (%s, %s, %s);",
                (order_id, "OrderCreated", json.dumps(event_doc)),
            )
        conn.commit()

    producer = get_kafka_producer()
    if producer is not None:
        try:
            producer.send(KAFKA_ORDER_TOPIC, key=order_id, value=event_doc)
            producer.flush(timeout=2.0)
        except KafkaError as exc:
            logger.warning("Deferred Kafka publish for order %s to outbox sweeper: %s", order_id, exc)

    ORDERS_CREATED_TOTAL.labels(sku=payload.sku).inc()
    ORDER_CHECKOUT_SECONDS.observe(time.perf_counter() - t0)
    return created_row


@app.get("/api/v1/orders", response_model=List[OrderResponse])
def list_recent_orders():
    if db_pool is None:
        raise HTTPException(status_code=503, detail="Database unavailable")
    with db_pool.connection() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT order_id, customer_email, sku, quantity,
                       total_amount::FLOAT AS total_amount, status, trace_id,
                       created_by_pod, warehouse_node, tracking_number, created_at
                FROM orders
                ORDER BY created_at DESC
                LIMIT 25;
                """
            )
            return cur.fetchall()


@app.get("/api/v1/stats")
def get_platform_stats():
    if db_pool is None:
        raise HTTPException(status_code=503, detail="Database unavailable")
    with db_pool.connection() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT
                    COUNT(*)::INT AS total_orders,
                    COUNT(*) FILTER (WHERE status = 'PENDING')::INT AS pending_orders,
                    COUNT(*) FILTER (WHERE status = 'FULFILLED')::INT AS fulfilled_orders,
                    COALESCE(SUM(total_amount), 0)::FLOAT AS gross_revenue
                FROM orders;
                """
            )
            stats = cur.fetchone()
    return {
        **stats,
        "serving_pod": POD_HOSTNAME,
        "kafka_topic": KAFKA_ORDER_TOPIC,
        "oci_tenancy": "vaibhavCodian",
    }
