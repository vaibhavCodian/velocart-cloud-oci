# Vultr Technical Assessment Deliverables & Evidence Guide (`docs/`)

This directory consolidates your Vultr Scenario 2 submission artifacts deployed on OCI (`vaibhavCodian`):

1. **PDF Report Source:** [`VULTR_ASSESSMENT_REPORT_TEMPLATE.md`](./VULTR_ASSESSMENT_REPORT_TEMPLATE.md) — ready to export to PDF after inserting screenshots.
2. **Architecture Decision Records (`docs/adr/`):** Defends Kong OSS DB-less on DMZ VM, Apache Kafka 3.8 KRaft on OKE, and Cloud-Portable PostgreSQL 16.
3. **Screenshots Checklist (`docs/screenshots/`):** Capture these 6 screenshots before running `./setup/99_teardown.sh`:
   * `01-oci-vcn-subnets-and-kong-vm.png`: OCI VCN console showing `velocart-dmz-public` vs `velocart-ilb-private` & `velocart-workers-private`.
   * `02-oke-cluster-and-argocd-green.png`: Argo CD UI / CLI showing synced `velocart-platform` and `velocart-workloads`.
   * `03-storefront-live-orders.png`: VeloCart Storefront UI (`http://<KONG_PUBLIC_IP>/`) showing orders moving `PENDING -> FULFILLED`.
   * `04-smoke-test-kong-headers.png`: Terminal output of `./setup/06_smoke_test_and_sim.sh` with `X-Edge-Gateway: velocart-kong-oci-dmz` and carrier tracking numbers.
   * `05-oke-private-nodes-hpa-pvc.png`: Output of `kubectl get nodes,pods,svc,pvc,hpa,pdb -n velocart -o wide`.
   * `06-kafka-kraft-consumer-lag.png`: Output of `./setup/07_capture_evidence.sh` showing zero lag on `velocart-fulfillment-cg`.
