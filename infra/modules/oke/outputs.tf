output "cluster_id" {
  value = oci_containerengine_cluster.oke_cluster.id
}

output "resolved_kubernetes_version" {
  value = local.resolved_k8s_version
}
