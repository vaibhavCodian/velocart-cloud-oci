variable "compartment_ocid" { type = string }
variable "name_prefix" { type = string }
variable "vcn_cidr" { type = string }
variable "dmz_public_cidr" { type = string }
variable "ilb_private_cidr" { type = string }
variable "workers_private_cidr" { type = string }
variable "freeform_tags" { type = map(string) }
