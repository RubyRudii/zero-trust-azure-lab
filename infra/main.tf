locals {
  tags = merge({
    project    = "zero-trust-azure-lab"
    managed_by = "terraform"
  }, var.tags)

  # First /24 of each network. The rest is free for later phases.
  subnets = { for tier, cidr in var.address_spaces : tier => cidrsubnet(cidr, 8, 1) }

  # Every connection in the lab, listed once per direction. Peered networks
  # can only talk where a pair appears here. "from" and "to" are enforced on
  # both ends: outbound on the source and inbound on the destination.
  flows = {
    mgmt-to-app-https = { from = "hub", to = "app", port = 443, priority = 100 }
    app-to-data-db    = { from = "app", to = "data", port = var.database_port, priority = 110 }
  }
}

resource "azurerm_resource_group" "lab" {
  name     = "rg-${var.prefix}"
  location = var.location
  tags     = local.tags
}

resource "azurerm_virtual_network" "tier" {
  for_each = var.address_spaces

  name                = "vnet-${var.prefix}-${each.key}"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  address_space       = [each.value]
  tags                = local.tags
}

module "segment" {
  source   = "./modules/segment"
  for_each = local.subnets

  name                 = "${var.prefix}-${each.key}"
  location             = azurerm_resource_group.lab.location
  resource_group_name  = azurerm_resource_group.lab.name
  virtual_network_name = azurerm_virtual_network.tier[each.key].name
  address_prefix       = each.value
  tags                 = local.tags

  allow_inbound = {
    for name, flow in local.flows : name => {
      priority = flow.priority
      port     = flow.port
      peer     = local.subnets[flow.from]
    } if flow.to == each.key
  }

  allow_outbound = {
    for name, flow in local.flows : name => {
      priority = flow.priority
      port     = flow.port
      peer     = local.subnets[flow.to]
    } if flow.from == each.key
  }
}
