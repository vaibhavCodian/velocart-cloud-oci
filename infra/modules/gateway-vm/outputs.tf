output "public_ip" {
  value = oci_core_instance.kong_vm.public_ip
}

output "private_ip" {
  value = oci_core_instance.kong_vm.private_ip
}
