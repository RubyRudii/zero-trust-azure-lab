output "resource_group_name" {
  description = "Resource group that holds the whole lab."
  value       = azurerm_resource_group.lab.name
}

output "subnet_ids" {
  description = "Subnet ID per segment."
  value       = { for tier, segment in module.segment : tier => segment.subnet_id }
}

output "allowed_flows" {
  description = "Every connection the lab permits. Anything not listed is denied."
  value = {
    for name, flow in local.flows :
    name => "${local.subnets[flow.from].cidr} -> ${local.subnets[flow.to].cidr} tcp/${flow.port}"
  }
}
