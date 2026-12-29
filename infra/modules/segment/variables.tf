variable "name" {
  description = "Suffix for the subnet and security group names."
  type        = string
}

variable "location" {
  description = "Azure region."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group to create the segment in."
  type        = string
}

variable "virtual_network_name" {
  description = "Virtual network the subnet belongs to."
  type        = string
}

variable "address_prefix" {
  description = "CIDR block of the subnet."
  type        = string
}

variable "delegation" {
  description = "Azure service that takes over the subnet, such as Microsoft.Web/serverFarms. Null for an ordinary subnet."
  type        = string
  default     = null
}

variable "allow_inbound" {
  description = "TCP connections allowed in. peer is the source CIDR."
  type = map(object({
    priority = number
    port     = number
    peer     = string
  }))
  default = {}
}

variable "allow_outbound" {
  description = "TCP connections allowed out. peer is the destination CIDR."
  type = map(object({
    priority = number
    port     = number
    peer     = string
  }))
  default = {}
}

variable "tags" {
  description = "Tags for the security group."
  type        = map(string)
  default     = {}
}
