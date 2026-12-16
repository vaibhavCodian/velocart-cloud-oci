# VeloCart Microservices & Event-Driven Supply Chain (`app/`)

Four cloud-agnostic containerized microservices deployed onto Private OKE Worker Nodes via Argo CD.

## 1. Checkout & Kafka Supply-Chain Sequence

~~~text
Storefront / Sim      Kong DMZ VM         Order Service (FastAPI)     Kafka KRaft Bus       Fulfillment Worker
       |                   |                        |                        |                       |
       |-- POST /orders -->|                        |                        |                       |
       |                   |-- Add Trace-Id UUID -->|                        |                       |
       |                   |   Enforce Rate Limit   |-- INSERT 'PENDING' --->| (PostgreSQL 16)       |
       |                   |                        |--INSERT order_events ->|                       |
       |                   |                        |--Publish OrderCreated->|                       |
       |<-- 201 Created ---|<-- 201 Created --------|                        |                       |
       |                   |                        |                        |-- Consume Event ----->|
       |                   |                        |                        |                       |-- Row Lock FOR UPDATE
       |                   |                        |                        |                       |-- Deduct SKU Stock
       |                   |                        |                        |                       |-- Assign Warehouse/Trk
       |                   |                        |                        |                       |-- UPDATE 'FULFILLED'
       |-- GET /orders --->|----------------------->|----------------------->| (Read PostgreSQL 16)  |
       |<-- 'FULFILLED' ---|<-----------------------|                        |                       |
~~~

## 2. Microservice Overview

* **`storefront-ui` (`:8080`):** Unprivileged Nginx 1.27 SPA showing live Kong DMZ trace headers, OKE serving pod hostname, real-time KPI cards, a 5-order Kafka burst button, and an auto-polling fulfillment table.
* **`order-service` (`:8000`):** Stateless Python 3.12 FastAPI service with `psycopg_pool`, automatic PostgreSQL 16 table bootstrap + SKU seeding, Prometheus `/metrics`, `/healthz` & `/readyz`, and Kafka event publishing.
* **`fulfillment-worker` (`:8081`):** Python 3.12 Kafka consumer group (`velocart-fulfillment-cg`) performing ACID idempotent stock deduction, warehouse routing, carrier tracking generation, and a 12-second outbox fallback sweeper.
* **`traffic-sim`:** Steady & burst synthetic load generator keeping OKE pods active (also preventing OCI Always-Free idle compute reclamation) and triggering HPA scale-out.
