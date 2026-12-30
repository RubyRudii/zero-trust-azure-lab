output "subnet_id" {
  description = "ID of the subnet."
  value       = azurerm_subnet.this.id

  # Nothing may be placed in the subnet until its deny rules are attached.
  depends_on = [azurerm_subnet_network_security_group_association.this]
}

locals {
  all_rules = concat(
    values(azurerm_network_security_rule.allow_inbound),
    values(azurerm_network_security_rule.allow_outbound),
    values(azurerm_network_security_rule.deny_all),
  )
}

output "rules" {
  description = "Every custom rule on the segment, exposed so tests can check the policy."
  value = [
    for rule in local.all_rules : {
      direction   = rule.direction
      access      = rule.access
      priority    = rule.priority
      protocol    = rule.protocol
      source      = rule.source_address_prefix
      destination = rule.destination_address_prefix
      port        = rule.destination_port_range
    }
  ]
}

output "default_outbound_access_enabled" {
  description = "Whether Azure's implicit internet access is on. Should always be false."
  value       = azurerm_subnet.this.default_outbound_access_enabled
}
