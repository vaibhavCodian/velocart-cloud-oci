data "oci_containerengine_cluster_option" "cluster_opts" {
  cluster_option_id = "all"
  compartment_id    = var.compartment_ocid
}

data "oci_containerengine_node_pool_option" "node_opts" {
  node_pool_option_id = "all"
  compartment_id      = var.compartment_ocid
}

locals {
  # Dynamically select latest available OKE Kubernetes version if requested version is unavailable in region
  available_k8s_versions = data.oci_containerengine_cluster_option.cluster_opts.kubernetes_versions
  resolved_k8s_version = contains(local.available_k8s_versions, var.kubernetes_version) ? var.kubernetes_version : local.available_k8s_versions[length(local.available_k8s_versions) - 1]

  k8s_version_num = trimprefix(local.resolved_k8s_version, "v")
  is_arm_shape    = length(regexall("\\.A1\\.|\\.A2\\.", var.node_shape)) > 0
  is_flex_shape   = length(regexall("\\.Flex$", var.node_shape)) > 0

  # Filter OKE Oracle Linux 8 images matching BOTH CPU architecture (aarch64 vs x86_64) AND K8s version
  matching_arch_k8s_images = [
    for s in data.oci_containerengine_node_pool_option.node_opts.sources :
    s.image_id
    if length(regexall("Oracle-Linux-8.*OKE-${local.k8s_version_num}", s.source_name)) > 0
    && (local.is_arm_shape ? length(regexall("aarch64", s.source_name)) > 0 : length(regexall("aarch64", s.source_name)) == 0)
  ]

  fallback_arch_images = [
    for s in data.oci_containerengine_node_pool_option.node_opts.sources :
    s.image_id
    if length(regexall("Oracle-Linux-8.*OKE", s.source_name)) > 0
    && (local.is_arm_shape ? length(regexall("aarch64", s.source_name)) > 0 : length(regexall("aarch64", s.source_name)) == 0)
  ]

  selected_node_image_id = length(local.matching_arch_k8s_images) > 0 ? local.matching_arch_k8s_images[0] : local.fallback_arch_images[0]
}

resource "oci_containerengine_cluster" "oke_cluster" {
  compartment_id     = var.compartment_ocid
  kubernetes_version = local.resolved_k8s_version
  name               = "${var.name_prefix}-oke-poc"
  vcn_id             = var.vcn_id
  type               = "BASIC_CLUSTER" # Free OCI OKE control plane!
  freeform_tags      = var.freeform_tags

  endpoint_config {
    is_public_ip_enabled = true
    subnet_id            = var.k8s_api_subnet_id
  }

  options {
    service_lb_subnet_ids = [var.private_lb_subnet_id]

    kubernetes_network_config {
      pods_cidr     = "10.244.0.0/16"
      services_cidr = "10.96.0.0/16"
    }
  }
}

resource "oci_containerengine_node_pool" "worker_pool" {
  cluster_id         = oci_containerengine_cluster.oke_cluster.id
  compartment_id     = var.compartment_ocid
  kubernetes_version = local.resolved_k8s_version
  name               = "${var.name_prefix}-private-workers"
  node_shape         = var.node_shape
  ssh_public_key     = var.ssh_public_key
  freeform_tags      = var.freeform_tags

  dynamic "node_shape_config" {
    for_each = local.is_flex_shape ? [1] : []
    content {
      ocpus         = var.node_ocpus
      memory_in_gbs = var.node_memory_gbs
    }
  }

  node_source_details {
    source_type             = "IMAGE"
    image_id                = "ocid1.image.oc1.ap-mumbai-1.aaaaaaaaxrcwbdqxfh2frv7uqe3pzshomkhza5rneenkkso7m3uwxaqkshpq"
    boot_volume_size_in_gbs = 50
  }

  node_config_details {
    size = var.node_count

    placement_configs {
      availability_domain = var.availability_domain
      subnet_id           = var.worker_node_subnet_id
    }
  }
}
