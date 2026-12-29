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

output "app_name" {
  description = "Name of the web app."
  value       = azurerm_linux_web_app.lab.name
}

output "app_url" {
  description = "Address of the web app. Reachable only from the management network, or from setup_ip while it is set."
  value       = "https://${azurerm_linux_web_app.lab.default_hostname}"
}

output "app_identity_name" {
  description = "Name of the app's managed identity, which is also its database user name."
  value       = azurerm_user_assigned_identity.app.name
}

output "sql_server_fqdn" {
  description = "Host name of the SQL server."
  value       = azurerm_mssql_server.lab.fully_qualified_domain_name
}

output "sql_database_name" {
  description = "Name of the database."
  value       = azurerm_mssql_database.lab.name
}
