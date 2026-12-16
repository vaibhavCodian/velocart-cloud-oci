# ADR-002: Apache Kafka 3.8 KRaft Mode on OCI Block Volume CSI (`oci-bv`)

* **Status:** Accepted
* **Context:** Order submission must remain fast and available even during supply-chain fulfillment spikes or worker restarts.
* **Decision:** Deploy Apache Kafka 3.8 in ZooKeeper-less KRaft mode (`StatefulSet` + 10Gi `oci-bv` PVC) with 3 partitions on `supplychain.orders`, paired with an outbox fallback sweeper in `fulfillment-worker`.
* **Consequences:** Low memory footprint (<700Mi), durable persistent storage, and 100% portability to **Vultr Kubernetes Engine (VKE)** Block Storage CSI.
