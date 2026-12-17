# VeloCart (`velocart-cloud-oci`) — Oracle Cloud Infrastructure (OCI) Edition

**Velocity Cloud-Agnostic Retail Tier — Event-Driven Three-Tier Microservices Platform**

* **OCI Account / Tenancy:** `vaibhavCodian`
* **OCI Administrator User:** `vaibhavshukla.try@gmail.com`
* **Assessment Context:** Vultr Cloud & DevOps Technical Assessment — *Scenario 2: Application Architecture and Deployment*

---

## 1. Architectural Vision: Proven Multi-Cloud Portability (GCP -> OCI -> Vultr)

**VeloCart** is an event-driven, three-tier microservices e-commerce platform built strictly on **open Linux and CNCF primitives** (**Kong OSS DB-less, Kubernetes, Argo CD, Apache Kafka 3.8 KRaft, and PostgreSQL 16**).

Because zero proprietary cloud SDKs or lock-in services are used in the application or GitOps layers, VeloCart pivoted seamlessly onto **Oracle Cloud Infrastructure (OCI)** (leveraging OCI VCN, Compute, OKE Basic Cluster, OCIR, and Block Volumes) and maps 1:1 to **Vultr Cloud Compute, Vultr Kubernetes Engine (VKE), and Vultr Managed Databases**.

---

## 2. End-to-End OCI Runtime Data-Plane Architecture (ASCII Diagram)

~~~text
                         [ Browser UI / traffic-sim ]
                                      |
                             HTTP (80 / 8000)
                                      v
+---------------- OCI Tenancy: vaibhavCodian (velocart-poc) -----------------+
|                     Custom VCN: velocart-vcn (10.20.0.0/16)                |
|                                                                            |
|  [ Tier 1: Public DMZ Subnet (10.20.1.0/24) + Internet Gateway ]           |
|  +----------------------------------------------------------------------+  |
|  | OCI Compute VM: velocart-kong-edge-01 (Ubuntu 22.04 + Kong OSS 3.7)  |  |
|  | - Declarative DB-less Mode (kong.yml), Rate Limiting (120 req/min)   |  |
|  | - Correlation-ID UUID, CORS, X-Edge-Gateway & Tenancy Trace Headers  |  |
|  | - Host iptables hardened; Admin API locked to 127.0.0.1              |  |
|  +----------------------------------+-----------------------------------+  |
|                                     | Private VCN Route & Security List    |
|                                     v                                      |
|  [ Tier 2a: Private Internal LB Subnet (10.20.2.0/24) ]                    |
|  +----------------------------------------------------------------------+  |
|  | OCI Flexible Internal Load Balancer (Private IP Only, 10Mbps Shape)  |  |
|  +----------------------------------+-----------------------------------+  |
|                                     |                                      |
|                                     v                                      |
|  [ Tier 2b: Private OKE Worker Subnet (10.20.3.0/24) + NAT + Service GW ]  |
|  +----------------------------------------------------------------------+  |
|  | OKE Basic Cluster: velocart-oke-poc (Private Worker Nodes Only)      |  |
|  |                                                                      |  |
|  |   [ internal-gateway-router ] (2 Pods, PDB)                          |  |
|  |          |                        |                                  |  |
|  |  Path: / |                        | Path: /api/*, /healthz, /metrics |  |
|  |          v                        v                                  |  |
|  |   [ storefront-ui ]        [ order-service ] (FastAPI, HPA 2..6) --+ |  |
|  |   (Nginx SPA, HPA)                |                                | |  |
|  |                                   | Publish 'OrderCreated' Event   | |  |
|  |                                   v                                | |  |
|  |                       [ Apache Kafka 3.8 KRaft ]                   | |  |
|  |                        topic: supplychain.orders (3 Partitions)    | |  |
|  |                        PVC: 10Gi OCI Block Volume (oci-bv)         | |  |
|  |                                   |                                | |  |
|  |                                   | Consume (CG: fulfillment-cg)   | |  |
|  |                                   v                                | |  |
|  |                      [ fulfillment-worker ] (Python, HPA 2..4) ----+ |  |
|  |                                                                    | |  |
|  |  [ Tier 3: Persistent Relational Data Tier (Private ClusterIP) ]   | |  |
|  |  +--------------------------------------------------------------+  | |  |
|  |  | PostgreSQL 16 StatefulSet (20Gi OCI Block Volume CSI oci-bv) |<-+ |  |
|  |  | - Portable DATABASE_URL Secret (drop-in for Managed Cloud PG)|    |  |
|  |  +--------------------------------------------------------------+    |  |
|  +----------------------------------------------------------------------+  |
+----------------------------------------------------------------------------+
~~~

---

## 3. GitOps & CI/CD Control-Plane Flow

~~~text
  GitHub Repository (github.com/vaibhavCodian/velocart-cloud-oci)
     |
     +---> Push to infra/** or gateway/**
     |        `--> GitHub Actions: infra-terraform-oci.yml
     |               |-- terraform fmt & validate (oracle/oci provider)
     |               `-- Trivy IaC security scan
     |
     `---> Push to app/**
              `--> GitHub Actions: app-build-push-ocir.yml
                     |-- FastAPI Unit Tests & Ruff Linter
                     |-- Build & Push Multi-Arch Images to OCI Registry (OCIR)
                     `-- Commit updated image tag to gitops/workloads/*
                                      |
                                      v
                         [ Argo CD inside Private OKE ]
                           |-- Sync Wave 1: Namespace, PG16, Kafka KRaft, Internal LB
                           `-- Sync Wave 2: Storefront, Order API, Worker, Sim, HPA, PDB
~~~

---

## 4. Repository Structure

~~~text
velocart-cloud-oci/
├── .github/workflows/           # OCI Terraform CI, OCIR Image Build/Bump & Lint Gates
├── setup/                       # Beginner-friendly OCI numbered scripts (00 -> 99)
├── infra/                       # Modular OCI Terraform IaC (vcn, oke, gateway-vm)
├── gateway/                     # Kong OSS 3.7 DB-less config, Compose & iptables bootstrap
├── app/                         # Microservices & Synthetic Traffic Scaffold
│   ├── storefront-ui/           # Live dark-mode hardware catalog & Kafka fulfillment UI
│   ├── order-service/           # Synchronous FastAPI REST API -> PostgreSQL + Kafka
│   ├── fulfillment-worker/      # Asynchronous Kafka Consumer -> Stock & Tracking updater
│   └── traffic-sim/             # Steady & burst checkout generator for HPA proof
├── gitops/                      # Argo CD App-of-Apps, PG16, Kafka KRaft, OCI ILB, HPA/PDB
├── docs/                        # Vultr PDF Report template, ADRs & screenshot checklist
├── docker-compose.local.yml     # 60-second local full-stack verification
└── Makefile                     # Single-command operational targets
~~~

---

## 5. Beginner-Friendly OCI Deployment Guide (OCI Cloud Shell Recommended!)

If you are new to OCI, **OCI Cloud Shell** (the `>_` terminal icon in the top-right bar of the OCI Console logged in as `vaibhavshukla.try@gmail.com` inside tenancy `vaibhavCodian`) already has `oci`, `terraform`, `kubectl`, `docker`, `jq`, and pre-authenticated session tokens ready!

Full step-by-step details live in [`setup/README.md`](./setup/README.md).

~~~bash
# 1. Auto-discover Tenancy OCID, Home Region, Compartment, SSH keys & OCIR repos
./setup/01_oci_bootstrap.sh

# 2. Provision OCI VCN, Subnets, OKE Basic Cluster & Kong Edge DMZ Compute VM
./setup/02_terraform_apply.sh

# 3. Build & push architecture-matched container images to OCI Registry (OCIR)
./setup/03_build_push_images.sh

# 4. Configure OKE kubeconfig, Argo CD, PostgreSQL 16, Kafka KRaft & Workloads
./setup/04_argocd_gitops.sh

# 5. Wire OKE Internal LB IP into Kong DMZ VM, unlock iptables & verify routing
./setup/05_kong_gateway_sync.sh

# 6. Run live Order -> Kafka -> Fulfillment smoke test & capture PDF report proof
./setup/06_smoke_test_and_sim.sh
./setup/07_capture_evidence.sh
~~~

When finished capturing screenshots for your Vultr submission, tear down cleanly:

~~~bash
./setup/99_teardown.sh
~~~

---

## 6. Cross-Cloud Portability Matrix (OCI <-> GCP <-> Vultr)

| Architectural Tier | OCI Implementation (`vaibhavCodian`) | GCP Equivalent | Vultr Target Equivalent | App / YAML Delta |
| :--- | :--- | :--- | :--- | :--- |
| **Edge DMZ Gateway** | OCI Compute VM + Kong OSS DB-less | GCE VM + Kong OSS DB-less | **Vultr Cloud Compute** + Kong OSS | **0% delta** |
| **Kubernetes Engine** | OKE Basic Cluster (Free Control Plane) | Private GKE Standard | **Vultr Kubernetes Engine (VKE)** | **0% workload delta** |
| **Internal Ingress** | OCI Internal Flexible LB (`10.20.2.x`) | GCP Internal LB (`10.10.2.200`) | **Vultr VPC 2.0 Internal LB** | **Service annotations** |
| **Supply-Chain Bus** | Kafka 3.8 KRaft on `oci-bv` Block CSI | Kafka 3.8 KRaft on `standard-rwo` | Kafka 3.8 KRaft on **Vultr Block CSI** | **`storageClassName`** |
| **Relational DB** | PostgreSQL 16 (`oci-bv` / OCI PG) | Cloud SQL PostgreSQL 16 | **Vultr Managed PostgreSQL** | **`DATABASE_URL` secret** |
