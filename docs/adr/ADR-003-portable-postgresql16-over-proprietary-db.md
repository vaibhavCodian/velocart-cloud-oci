# ADR-003: Standard PostgreSQL 16 Over Proprietary Oracle Database Services

* **Status:** Accepted
* **Context:** OCI's free managed database offerings emphasize Oracle Autonomous DB or MySQL, whereas enterprise multi-cloud portability to Vultr Managed PostgreSQL benefits from standard PostgreSQL 16 wire compatibility.
* **Decision:** Deploy PostgreSQL 16 on a dedicated 20Gi `oci-bv` Block Volume StatefulSet inside the private OKE subnet, wired exclusively via a standard `DATABASE_URL` Kubernetes Secret.
* **Consequences:** Preserves 100% SQL compatibility across local Docker Compose, OCI OKE, GCP Cloud SQL, and **Vultr Managed Databases for PostgreSQL**.
