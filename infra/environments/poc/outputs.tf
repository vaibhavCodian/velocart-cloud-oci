output "vcn_id" {
  description = "OCID of the VeloCart OCI VCN"
  value       = module.vcn.vcn_id
}

output "private_lb_subnet_id" {
  description = "OCID of the Private Internal Load Balancer subnet (10.20.2.0/24)"
  value       = module.vcn.ilb_private_subnet_id
}

output "oke_cluster_id" {
  description = "OCID of the OKE Basic Cluster"
  value       = module.oke.cluster_id
}

output "kong_gateway_public_ip" {
  description = "Public IPv4 address of the Kong OSS DMZ API Gateway VM"
  value       = module.gateway_vm.public_ip
}

output "kong_gateway_private_ip" {
  description = "Private VCN IPv4 address of the Kong OSS DMZ API Gateway VM"
  value       = module.gateway_vm.private_ip
}
