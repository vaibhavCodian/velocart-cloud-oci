# Technical Assessment Report: VeloCart Cloud-Agnostic E-Commerce Platform

* **Candidate:** Vaibhav Shukla (`vaibhavshukla.try@gmail.com`)
* **Selected Scenario:** Scenario 2 — *Application Architecture and Deployment*
* **Cloud Deployment Tenancy:** Oracle Cloud Infrastructure (`vaibhavCodian`)
* **Git Repository:** `github.com/vaibhavCodian/velocart-cloud-oci`

---

## 1. Executive Summary & Real-World Multi-Cloud Validation

**VeloCart** is a production-patterned, event-driven three-tier microservices e-commerce POC engineered around **strict network isolation, declarative GitOps delivery, horizontal pod autoscaling, and cloud-agnostic portability**.

Crucially, VeloCart's zero-lock-in architecture was **validated across two cloud designs during this POC**: originally modeled on GCP primitives and seamlessly deployed onto **Oracle Cloud Infrastructure (OCI)** without altering a single line of microservice Python/JS code, Kong routing policy, or workload Deployment logic. Every tier uses open CNCF and Linux primitives—**Kong OSS 3.7 (DB-less), Kubernetes (OKE), Argo CD, Apache Kafka 3.8 (KRaft), and PostgreSQL 16**—providing a frictionless migration path to **Vultr Cloud Compute, Vultr Kubernetes Engine (VKE), and Vultr Managed PostgreSQL**.

---

## 2. Three-Tier & Event-Driven System Architecture on OCI

~~~text
Internet Users / Synthetic Traffic Generator
        |
        v  (HTTP :80/:8000 -> VCN Public Security List + Hardened Host iptables)
+-------------------------------------------------------------------------+
| TIER 1: PUBLIC DMZ SUBNET (10.20.1.0/24 - Internet Gateway)             |
|  - OCI Compute VM: velocart-kong-edge-01 (Kong OSS 3.7 DB-less)         |
|  - Rate Limiting (120/min), Correlation-ID UUID, CORS, Edge Headers     |
+-----------------------------------+-------------------------------------+
                                    | (Private VCN Traffic Only)
                                    v
+-------------------------------------------------------------------------+
| TIER 2: PRIVATE OKE COMPUTE & INTERNAL LB (10.20.2.0/24 & 10.20.3.0/24) |
|  - OCI Internal Flexible Load Balancer (10Mbps, Private IP Only)        |
|  - OKE Basic Cluster (Private Worker Nodes, Outbound via NAT/Service GW)|
|  - Argo CD GitOps Control Plane (Sync Waves 1 & 2)                      |
|  - storefront-ui (Nginx SPA, HPA 2..4 Pods, PDB)                        |
|  - order-service (FastAPI REST API, HPA 2..6 Pods, PDB)                 |
|  - Apache Kafka 3.8 KRaft StatefulSet (topic: supplychain.orders, 10Gi) |
|  - fulfillment-worker (Kafka Consumer Group, HPA 2..4 Pods, PDB)        |
+-----------------------------------+-------------------------------------+
                                    | (Internal ClusterIP + DATABASE_URL)
                                    v
+-------------------------------------------------------------------------+
| TIER 3: PERSISTENT RELATIONAL DATA TIER                                 |
|  - PostgreSQL 16 StatefulSet backed by 20Gi OCI Block Volume (oci-bv)   |
|  - 100% wire-compatible with Vultr Managed Databases for PostgreSQL     |
+-------------------------------------------------------------------------+
~~~

---

## 3. Key Technology Choices & Trade-Off Analysis

1. **DMZ API Gateway — Kong OSS 3.7 (DB-less) on Dedicated Compute VM:**
   * Avoids cloud-proprietary API gateways while enforcing perimeter rate limiting, CORS, and `X-VeloCart-Trace-Id` injection in front of private Kubernetes subnets. DB-less declarative mode eliminates edge database operational overhead and maps 1:1 to a **Vultr Cloud Compute** edge VM.
2. **Container Orchestration & GitOps — Private OKE Basic Cluster + Argo CD:**
   * Worker nodes prohibit public VNIC IPs (`prohibit_public_ip_on_vnic = true`), pulling images over OCI Service Gateway and routing external traffic exclusively through the Kong DMZ VM -> OCI Internal Flexible Load Balancer.
3. **Asynchronous Supply-Chain Bus — Apache Kafka 3.8 in KRaft Mode:**
   * Removes ZooKeeper overhead (>60% memory savings) while decoupling sub-25ms customer checkout commits (`PENDING`) from downstream warehouse stock deduction and carrier tracking generation (`FULFILLED`).
4. **Relational Data Tier — Standard PostgreSQL 16 via `DATABASE_URL` Secret:**
   * Retains pure PostgreSQL 16 (`psycopg3` connection pooling) on persistent OCI Block Volumes (`oci-bv`) rather than locking SQL schemas into Oracle Autonomous DB, enabling zero-code cutover to **Vultr Managed PostgreSQL**.

---

## 4. Engineering Challenges Solved on OCI

* **OCI Ubuntu Kernel `iptables` Default Reject Rules:** Even with VCN Security Lists permitting TCP `80/8000`, OCI Canonical Ubuntu images ship with host-level `iptables` REJECT rules blocking non-SSH ports. Solved idempotently in `gateway/bootstrap.sh` with persisted `netfilter-persistent` rules.
* **Multi-Architecture Compute Flexibility (`x86_64` vs Ampere `aarch64`):** Automated Terraform image filtering (`Oracle-Linux-8.*OKE`) and Docker `--platform` matching in `setup/03_build_push_images.sh` so the stack deploys cleanly on either `VM.Standard.E4.Flex` (x86) or `VM.Standard.A1.Flex` (ARM).
* **Safe VCN Teardown Ordering:** Kubernetes-managed OCI Flexible Load Balancers hold subnet references that block Terraform VCN destruction if deleted out of order. Solved in `setup/99_teardown.sh` by deleting LoadBalancer Services prior to `terraform destroy`.
