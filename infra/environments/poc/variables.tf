variable "tenancy_ocid" {
  description = "OCI Tenancy OCID for account vaibhavCodian"
  type        = string
}

variable "compartment_ocid" {
  description = "Target OCI Compartment OCID (velocart-poc)"
  type        = string
}

variable "region" {
  description = "Target OCI Region (e.g., ap-mumbai-1 or ap-hyderabad-1)"
  type        = string
}

variable "oci_auth_mode" {
  description = "OCI Provider Auth Mode: 'SecurityToken' (OCI Cloud Shell) or 'ApiKey' (Local ~/.oci/config)"
  type        = string
  default     = "ApiKey"
}

variable "oci_config_profile" {
  description = "Profile name inside ~/.oci/config"
  type        = string
  default     = "DEFAULT"
}

variable "name_prefix" {
  description = "Prefix applied to all OCI VeloCart resources"
  type        = string
  default     = "velocart"
}

variable "ssh_public_key_path" {
  description = "Filesystem path to SSH public key injected into Kong VM & OKE nodes"
  type        = string
}

variable "kubernetes_version" {
  description = "Kubernetes version for OKE Basic Cluster"
  type        = string
  default     = "v1.31.1"
}

variable "oke_node_shape" {
  description = "OCI Compute shape for OKE worker nodes (VM.Standard.E4.Flex or VM.Standard.A1.Flex)"
  type        = string
  default     = "VM.Standard.E4.Flex"
}

variable "oke_node_ocpus" {
  description = "OCPUs per OKE worker node"
  type        = number
  default     = 2
}

variable "oke_node_memory_gbs" {
  description = "Memory (GB) per OKE worker node"
  type        = number
  default     = 16
}

variable "oke_node_count" {
  description = "Number of OKE worker nodes in private subnet"
  type        = number
  default     = 2
}

variable "kong_vm_shape" {
  description = "OCI Compute shape for Kong Edge DMZ VM"
  type        = string
  default     = "VM.Standard.E4.Flex"
}

variable "kong_vm_ocpus" {
  description = "OCPUs for Kong Edge DMZ VM (when using Flex shape)"
  type        = number
  default     = 1
}

variable "kong_vm_memory_gbs" {
  description = "Memory (GB) for Kong Edge DMZ VM (when using Flex shape)"
  type        = number
  default     = 4
}
