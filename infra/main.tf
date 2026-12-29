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
  peerings = {
    hub-to-app  = { from = "hub", to = "app" }
    app-to-hub  = { from = "app", to = "hub" }
    app-to-data = { from = "app", to = "data" }
    data-to-app = { from = "data", to = "app" }
  }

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

# There is deliberately no hub-to-data peering, so management has no network
# path to the database at all.
resource "azurerm_virtual_network_peering" "tier" {
  for_each = local.peerings

  name                         = "peer-${each.key}"
  resource_group_name          = azurerm_resource_group.lab.name
  virtual_network_name         = azurerm_virtual_network.tier[each.value.from].name
  remote_virtual_network_id    = azurerm_virtual_network.tier[each.value.to].id
  allow_virtual_network_access = true
  allow_forwarded_traffic      = false
  allow_gateway_transit        = false
  use_remote_gateways          = false

  # Wait for the deny rules, so networks are never joined while still open.
  depends_on = [module.segment]
}
