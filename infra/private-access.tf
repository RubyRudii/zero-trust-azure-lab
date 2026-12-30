# A private endpoint gives a service an address inside one of our subnets. The
# matching DNS zone makes its normal host name resolve to that address, but
# only in the one network that is allowed to use it.
locals {
  private_access = {
    sql = {
      resource_id = azurerm_mssql_server.lab.id
      subresource = "sqlServer"
      dns_zone    = "privatelink.database.windows.net"
      placed_in   = "data"
      used_from   = "app"
    }
    vault = {
      resource_id = azurerm_key_vault.lab.id
      subresource = "vault"
      dns_zone    = "privatelink.vaultcore.azure.net"
      placed_in   = "data"
      used_from   = "app"
    }
    web = {
      resource_id = azurerm_linux_web_app.lab.id
      subresource = "sites"
      dns_zone    = "privatelink.azurewebsites.net"
      placed_in   = "app"
      used_from   = "hub"
    }
  }
}

resource "azurerm_private_dns_zone" "service" {
  for_each = local.private_access

  name                = each.value.dns_zone
  resource_group_name = azurerm_resource_group.lab.name
  tags                = local.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "service" {
  for_each = local.private_access

  name                  = "link-${each.key}-${each.value.used_from}"
  resource_group_name   = azurerm_resource_group.lab.name
  private_dns_zone_name = azurerm_private_dns_zone.service[each.key].name
  virtual_network_id    = azurerm_virtual_network.tier[each.value.used_from].id
  tags                  = local.tags
}

resource "azurerm_private_endpoint" "service" {
  for_each = local.private_access

  name                = "pe-${var.prefix}-${each.key}"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  subnet_id           = module.segment[each.value.placed_in].subnet_id
  tags                = local.tags

  private_service_connection {
    name                           = "connection-${each.key}"
    private_connection_resource_id = each.value.resource_id
    subresource_names              = [each.value.subresource]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [azurerm_private_dns_zone.service[each.key].id]
  }
}
