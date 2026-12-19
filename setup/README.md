# VeloCart OCI Turnkey Setup Guide (`/setup`)

Welcome to the OCI automation suite tailored for account **`vaibhavCodian`** (`vaibhavshukla.try@gmail.com`). Even if this is your very first day on Oracle Cloud Infrastructure, these numbered scripts handle OCI's unique nuances automatically.

---

## 1. Five OCI Gotchas We Automated For You

1. **Zero Manual OCID Hunting:** `01_oci_bootstrap.sh` queries the OCI IAM API to automatically discover your **Tenancy OCID**, **Home Region**, **Object Storage / OCIR Namespace**, and **User OCID** for `vaibhavshukla.try@gmail.com`.
2. **Works Directly in OCI Cloud Shell (`SecurityToken`) OR Laptop (`ApiKey`):** `02_terraform_apply.sh` detects `OCI_CLI_AUTH=security_token` inside OCI Cloud Shell so you do not have to manually create `~/.oci/oci_api_key.pem` keys to run Terraform.
3. **OCI Host-Level `iptables` Firewall Trap Solved:** OCI Ubuntu images block TCP `80` and `8000` at the Linux kernel level even when VCN Security Lists allow them. `gateway/bootstrap.sh` explicitly opens `80, 443, 8000` in `iptables` and persists the rules.
4. **Trial Credits (`E4.Flex` x86) vs. Always-Free (`A1.Flex` ARM) Auto-Detection:** By default, OKE uses `VM.Standard.E4.Flex` (x86_64) which provisions reliably on OCI Free Trial $300 credits without Ampere A1 capacity waitlists. If you switch `OKE_NODE_SHAPE=VM.Standard.A1.Flex` in `00_env.sh`, Terraform automatically selects the `aarch64` OKE node image and `03_build_push_images.sh` automatically builds `linux/arm64` Docker images!
5. **Automatic OCIR Token & Kubernetes Pull Secret:** `01_oci_bootstrap.sh` creates the 4 OCIR repositories and generates an OCI Auth Token via CLI (if <2 exist) so `03_build_push_images.sh` and OKE image pulls work seamlessly.

---

## 2. Numbered Automation Pipeline (ASCII Flow)

~~~text
  [00_env.sh]  (Tenancy: vaibhavCodian | User: vaibhavshukla.try@gmail.com)
       |
       v
  [01_oci_bootstrap.sh]
       |-- Discovers Tenancy OCID, Home Region, OCIR Namespace & User OCID
       |-- Creates or reuses dedicated OCI Compartment 'velocart-poc'
       |-- Generates dedicated Ed25519 SSH keypair (setup/.oci_ssh_key)
       |-- Creates 4 OCIR repositories + OCIR Auth Token (or prompts if 2 exist)
       `-- Writes discovered values to setup/.runtime.env
       |
       v
  [02_terraform_apply.sh]
       |-- Auto-selects Cloud Shell SecurityToken auth or local ApiKey auth
       |-- Provisions VCN (10.20.0.0/16), IGW, NAT GW, Service GW & 3 Subnets
       |-- Provisions OKE Basic Cluster (Free Control Plane) + Worker Node Pool
       `-- Provisions Kong Edge DMZ Compute VM & exports IPs/OCIDs
       |
       v
  [03_build_push_images.sh]
       |-- Logs Docker into <region>.ocir.io using <namespace>/<username>
       |-- Auto-matches linux/amd64 or linux/arm64 to OKE_NODE_SHAPE
       `-- Builds & pushes storefront-ui, order-service, fulfillment-worker, traffic-sim
       |
       v
  [04_argocd_gitops.sh]
       |-- Generates OKE kubeconfig (setup/kubeconfig_oke)
       |-- Installs Argo CD v2.12.3 (--server-side)
       |-- Creates K8s Secrets: ocir-registry-secret & velocart-db-secret
       |-- Deploys PostgreSQL 16 & Kafka 3.8 KRaft on OCI Block Volumes (oci-bv)
       |-- Deploys OCI Internal Flexible Load Balancer in Private Subnet (10.20.2.0/24)
       `-- Applies Microservices, HPAs & PDBs; captures OKE_ILB_PRIVATE_IP
       |
       v
  [05_kong_gateway_sync.sh]
       |-- Injects OKE_ILB_PRIVATE_IP into gateway/kong.yml
       |-- Uploads config via SSH (setup/.oci_ssh_key) to ubuntu@<KONG_PUBLIC_IP>
       `-- Unlocks host iptables, reloads Kong DB-less & verifies HTTP 200 /healthz
       |
       v
  [06_smoke_test_and_sim.sh]  --->  [07_capture_evidence.sh]  --->  [99_teardown.sh]
~~~

---

## 3. Running in OCI Cloud Shell (Fastest Path for OCI Newcomers)

1. Log in to **Oracle Cloud Console** (`vaibhavCodian` / `vaibhavshukla.try@gmail.com`).
2. Click the **Cloud Shell** icon (`>_`) in the top-right header.
3. Upload or paste `generate_velocart_poc.sh`, run it, and enter the folder:
   ~~~bash
   chmod +x generate_velocart_poc.sh && ./generate_velocart_poc.sh
   cd velocart-cloud-oci
   ~~~
4. Execute Steps `01` through `07` in order!

> **Note on OCI Cloud Shell Docker Architecture:** If OCI Cloud Shell is running on an ARM or x86 host, check `uname -m`. Keep `OKE_NODE_SHAPE` aligned with Cloud Shell's native CPU (`VM.Standard.E4.Flex` for `x86_64`, `VM.Standard.A1.Flex` for `aarch64`) for ultra-fast native Docker builds without QEMU emulation! `00_env.sh` automatically picks the matching default shape based on `uname -m`!
