# VeloCart OCI Terraform Infrastructure Layer (`infra/`)

Modular Terraform IaC built with the official `oracle/oci` provider for OCI account **`vaibhavCodian`**.

---

## 1. Module Dependency Graph

~~~text
                  +----------------------------------------+
                  |    infra/environments/poc/main.tf      |
                  |  Auth: Cloud Shell Token OR ApiKey     |
                  +-------------------+--------------------+
                                      |
               +----------------------+----------------------+
               |                                             |
               v                                             |
+------------------------------+                             |
| modules/vcn                  |                             |
| - VCN: 10.20.0.0/16          |                             |
| - Internet, NAT & Service GW |                             |
| - Public DMZ   (10.20.1.0/24)|---------------+             |
| - Private ILB  (10.20.2.0/24)|-----+         |             |
| - Private Node (10.20.3.0/24)|---+ |         |             |
+------------------------------+   | |         |             |
                                   v v         v             v
                    +--------------------+   +--------------------+
                    | modules/oke        |   | modules/gateway-vm |
                    | - BASIC_CLUSTER    |   | - Ubuntu 22.04 VM  |
                    |   (Free Ctrl Plane)|   | - Auto x86/ARM img |
                    | - Private Workers  |   | - iptables + Kong  |
                    +--------------------+   +--------------------+
~~~

---

## 2. OCI VCN Subnet Segmentation (`10.20.0.0/16`)

| Subnet | CIDR | Access Type | Route Target | Purpose & Security Posture |
| :--- | :--- | :--- | :--- | :--- |
| **`velocart-dmz-public`** | `10.20.1.0/24` | Public | Internet Gateway | Hosts Kong Edge VM (`80, 443, 8000, 22`) and OKE K8s API Endpoint (`6443`). |
| **`velocart-ilb-private`** | `10.20.2.0/24` | **Private** | NAT + Service GW | Hosts OCI Internal Flexible Load Balancer; accepts TCP `80` strictly from VCN `10.20.0.0/16`. |
| **`velocart-workers-private`** | `10.20.3.0/24` | **Private** | NAT + Service GW | Hosts OKE Worker Nodes (`prohibit_public_ip_on_vnic = true`), Kafka KRaft, and PostgreSQL 16. |
