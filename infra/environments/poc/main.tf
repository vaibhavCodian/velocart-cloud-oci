provider "oci" {
  auth                = var.oci_auth_mode
  config_file_profile = var.oci_config_profile
  tenancy_ocid        = var.tenancy_ocid
  region              = var.region
}

data "oci_identity_availability_domains" "ads" {
  compartment_id = var.tenancy_ocid
}

locals {
  primary_ad = data.oci_identity_availability_domains.ads.availability_domains[0].name
  freeform_tags = {
    Project     = "velocart-cloud-poc"
    Tenancy     = "vaibhavCodian"
    ManagedBy   = "terraform"
    Assessment  = "vultr-scenario-2"
  }
}

# 1. Segmented OCI Virtual Cloud Network (VCN)
module "vcn" {
  source               = "../../modules/vcn"
  compartment_ocid     = var.compartment_ocid
  name_prefix          = var.name_prefix
  vcn_cidr             = "10.20.0.0/16"
  dmz_public_cidr      = "10.20.1.0/24"
  ilb_private_cidr     = "10.20.2.0/24"
  workers_private_cidr = "10.20.3.0/24"
  freeform_tags        = local.freeform_tags
}

# 2. Private Compute Tier: OKE Basic Cluster (Free Control Plane) + Worker Pool
module "oke" {
  source                = "../../modules/oke"
  compartment_ocid      = var.compartment_ocid
  availability_domain   = local.primary_ad
  name_prefix           = var.name_prefix
  vcn_id                = module.vcn.vcn_id
  k8s_api_subnet_id     = module.vcn.dmz_public_subnet_id
  private_lb_subnet_id  = module.vcn.ilb_private_subnet_id
  worker_node_subnet_id = module.vcn.workers_private_subnet_id
  kubernetes_version    = var.kubernetes_version
  node_shape            = var.oke_node_shape
  node_ocpus            = var.oke_node_ocpus
  node_memory_gbs       = var.oke_node_memory_gbs
  node_count            = var.oke_node_count
  ssh_public_key        = file(var.ssh_public_key_path)
  freeform_tags         = local.freeform_tags
}

# 3. Edge DMZ Tier: Kong OSS 3.7 DB-less API Gateway Compute Instance
module "gateway_vm" {
  source              = "../../modules/gateway-vm"
  compartment_ocid    = var.compartment_ocid
  availability_domain = local.primary_ad
  name_prefix         = var.name_prefix
  dmz_subnet_id       = module.vcn.dmz_public_subnet_id
  shape               = var.kong_vm_shape
  ocpus               = var.kong_vm_ocpus
  memory_gbs          = var.kong_vm_memory_gbs
  ssh_public_key      = file(var.ssh_public_key_path)
  kong_config_raw     = file("${path.module}/../../../gateway/kong.yml")
  compose_raw         = file("${path.module}/../../../gateway/docker-compose.yml")
  bootstrap_raw       = file("${path.module}/../../../gateway/bootstrap.sh")
  freeform_tags       = local.freeform_tags
}
