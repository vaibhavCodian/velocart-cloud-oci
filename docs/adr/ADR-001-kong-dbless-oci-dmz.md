# ADR-001: Kong OSS 3.7 Declarative DB-less Gateway on OCI DMZ Compute VM

* **Status:** Accepted
* **Context:** Private OKE microservices require an external DMZ API Gateway handling rate limiting, CORS, and distributed trace headers without cloud vendor lock-in.
* **Decision:** Run Kong OSS 3.7 in DB-less mode (`kong.yml`) on an Ubuntu 22.04 Compute VM in `velocart-dmz-public` (`10.20.1.0/24`), forwarding privately to an OCI Internal Flexible Load Balancer (`10.20.2.0/24`).
* **Consequences:** Identical gateway configuration runs unmodified on **Vultr Cloud Compute** or on-premises Linux edge nodes with zero edge database failure domain.
