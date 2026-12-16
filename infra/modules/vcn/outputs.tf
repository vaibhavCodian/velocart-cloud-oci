output "vcn_id" {
  value = oci_core_vcn.vcn.id
}

output "dmz_public_subnet_id" {
  value = oci_core_subnet.dmz_public.id
}

output "ilb_private_subnet_id" {
  value = oci_core_subnet.ilb_private.id
}

output "workers_private_subnet_id" {
  value = oci_core_subnet.workers_private.id
}
