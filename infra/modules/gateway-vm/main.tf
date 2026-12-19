data "oci_core_images" "ubuntu_2204" {
  compartment_id           = var.compartment_ocid
  operating_system         = "Canonical Ubuntu"
  operating_system_version = "22.04"
  shape                    = var.shape
  sort_by                  = "TIMECREATED"
  sort_order               = "DESC"
}

locals {
  is_flex_shape = length(regexall("\\.Flex$", var.shape)) > 0

  # Select full Ubuntu image (exclude Minimal images that omit standard iptables/curl utilities)
  standard_ubuntu_images = [
    for img in data.oci_core_images.ubuntu_2204.images :
    img.id if length(regexall("Minimal", img.display_name)) == 0
  ]
  selected_ubuntu_image_id = length(local.standard_ubuntu_images) > 0 ? local.standard_ubuntu_images[0] : data.oci_core_images.ubuntu_2204.images[0].id

  # Initial bootstrap target before Step 05 wires the live OKE Internal LB IP
  initial_kong_yml = replace(var.kong_config_raw, "__OKE_ILB_PRIVATE_IP__", "127.0.0.1")

  cloud_init_script = <<-EOT
    #!/usr/bin/env bash
    set -euo pipefail
    mkdir -p /opt/velocart-gateway

    cat <<'KONG_EOF' > /opt/velocart-gateway/kong.yml
    ${local.initial_kong_yml}
    KONG_EOF

    cat <<'COMPOSE_EOF' > /opt/velocart-gateway/docker-compose.yml
    ${var.compose_raw}
    COMPOSE_EOF

    cat <<'BOOT_EOF' > /opt/velocart-gateway/bootstrap.sh
    ${var.bootstrap_raw}
    BOOT_EOF

    chmod +x /opt/velocart-gateway/bootstrap.sh
    /opt/velocart-gateway/bootstrap.sh
  EOT
}

resource "oci_core_instance" "kong_vm" {
  fault_domain        = "FAULT-DOMAIN-1"
  compartment_id      = var.compartment_ocid
  availability_domain = var.availability_domain
  display_name        = "${var.name_prefix}-kong-edge-01"
  shape               = var.shape
  freeform_tags       = var.freeform_tags

  dynamic "shape_config" {
    for_each = local.is_flex_shape ? [1] : []
    content {
      ocpus         = var.ocpus
      memory_in_gbs = var.memory_gbs
    }
  }

  create_vnic_details {
    subnet_id        = var.dmz_subnet_id
    assign_public_ip = true
    display_name     = "${var.name_prefix}-kong-dmz-vnic"
    hostname_label   = "kongedge01"
  }

  source_details {
    source_type             = "image"
    source_id               = local.selected_ubuntu_image_id
    boot_volume_size_in_gbs = 50
  }

  metadata = {
    ssh_authorized_keys = var.ssh_public_key
    user_data           = base64encode(local.cloud_init_script)
  }
}
