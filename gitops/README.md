# VeloCart Declarative GitOps Layer for OCI OKE (`gitops/`)

Reconciled continuously by **Argo CD** inside the Private OKE Cluster (`velocart-oke-poc`).

## 1. Argo CD App-of-Apps & Sync-Wave Topology

~~~text
                       +---------------------------+
                       |   gitops/root-app.yaml    |
                       +-------------+-------------+
                                     |
                 +-------------------+-------------------+
                 |                                       |
                 v (Sync Wave 1)                         v (Sync Wave 2)
  +------------------------------+        +------------------------------+
  | apps/platform-app.yaml       |        | apps/workloads-app.yaml      |
  +--------------+---------------+        +--------------+---------------+
                 |                                       |
    +------------+------------+             +------------+------------+
    |         |        |      |             |            |            |
    v         v        v      v             v            v            v
[namespace] [PG16]  [Kafka] [OCI ILB]  [storefront] [order-svc] [fulfillment]
            oci-bv  oci-bv  10Mbps     +HPA +PDB    +HPA +PDB   +HPA +PDB
            20Gi    10Gi    Internal                            +[traffic-sim]
~~~

## 2. OCI Internal Flexible Load Balancer Pattern

`platform/ingress-ilb/internal-lb-gateway.yaml` provisions a private OCI Flexible Load Balancer (`10Mbps` shape) inside `velocart-ilb-private` (`10.20.2.0/24`) using official OCI Cloud Controller Manager annotations (`service.beta.kubernetes.io/oci-load-balancer-internal: "true"`).
