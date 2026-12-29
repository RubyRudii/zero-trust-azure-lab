variable "prefix" {
  description = "Short name used in every resource name."
  type        = string
  default     = "ztlab"

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{2,9}$", var.prefix))
    error_message = "Use 3-10 lowercase letters or digits, starting with a letter."
  }
}

variable "location" {
  description = "Azure region for all resources."
  type        = string
  default     = "eastus2"
}

variable "address_spaces" {
  description = "One /16 per network. They must not overlap, or peering fails."
  type = object({
    hub  = string
    app  = string
    data = string
  })
  default = {
    hub  = "10.10.0.0/16"
    app  = "10.20.0.0/16"
    data = "10.30.0.0/16"
  }

  validation {
    condition = alltrue([
      for cidr in values(var.address_spaces) : try(cidr == "${cidrhost(cidr, 0)}/16", false)
    ])
    error_message = "Each address space must be a /16 network address, such as 10.10.0.0/16."
  }

  validation {
    condition     = length(distinct(values(var.address_spaces))) == 3
    error_message = "The three address spaces must be different."
  }
}

variable "setup_ip" {
  description = "Your public IPv4 address, set only while deploying the app. Opens the web app and SQL server to this one address. Leave null to keep everything private."
  type        = string
  default     = null

  # Azure SQL treats 0.0.0.0 as "allow every Azure customer", so it is refused.
  validation {
    condition     = var.setup_ip == null || (can(cidrhost("${var.setup_ip}/32", 0)) && var.setup_ip != "0.0.0.0")
    error_message = "Use a single IPv4 address, such as 203.0.113.7."
  }
}

variable "tags" {
  description = "Extra tags for every resource."
  type        = map(string)
  default     = {}
}
