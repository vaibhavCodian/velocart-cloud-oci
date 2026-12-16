# VeloCart OCI Edge DMZ API Gateway (`gateway/`)

Implements Tier 1 (Public DMZ Edge) using **Kong OSS 3.7 in Declarative DB-less Mode** on an OCI Ubuntu 22.04 Compute VM inside `velocart-dmz-public` (`10.20.1.0/24`).

---

## 1. Edge Gateway Request Pipeline

~~~text
  Internet Client (HTTP :80 / :8000)
          |
          v
  +--------------------------------------------------------------------+
  | OCI Compute VM: velocart-kong-edge-01 (Host iptables 80/443/8000)  |
  | Kong OSS 3.7 Declarative DB-less (/kong/declarative/kong.yml)      |
  |                                                                    |
  |  [1] correlation-id       -> Injects X-VeloCart-Trace-Id (UUID)    |
  |  [2] rate-limiting        -> Enforces 120 req/min per Client IP    |
  |  [3] cors                 -> Standardized REST CORS headers        |
  |  [4] response-transformer -> Tags X-Edge-Gateway & X-OCI-Tenancy   |
  +---------------------------------|----------------------------------+
                                    | Private VCN Route Only
                                    v
             OCI Internal Flexible Load Balancer (10.20.2.x:80)
~~~

## 2. OCI Ubuntu Host Firewall (`iptables`) Automation

OCI Canonical Ubuntu images include preloaded `iptables` rules rejecting non-SSH ingress before Docker sees packets. `bootstrap.sh` idempotently inserts ACCEPT rules for ports `80, 443, 8000` ahead of the default `REJECT` line and persists them across reboots.
