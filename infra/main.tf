locals {
  tags = merge({
    project    = "zero-trust-azure-lab"
    managed_by = "terraform"
  }, var.tags)

  # "app" receives requests and "runtime" sends them. Azure requires separate
  # subnets for a web app's inbound endpoint and its outbound traffic.
  subnets = {
    hub     = { network = "hub", cidr = cidrsubnet(var.address_spaces.hub, 8, 1), delegation = null }
    app     = { network = "app", cidr = cidrsubnet(var.address_spaces.app, 8, 1), delegation = null }
    runtime = { network = "app", cidr = cidrsubnet(var.address_spaces.app, 8, 2), delegation = "Microsoft.Web/serverFarms" }
    data    = { network = "data", cidr = cidrsubnet(var.address_spaces.data, 8, 1), delegation = null }
  }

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
    mgmt-to-app-https     = { from = "hub", to = "app", port = 443, priority = 100 }
    runtime-to-data-sql   = { from = "runtime", to = "data", port = 1433, priority = 110 }
    runtime-to-data-vault = { from = "runtime", to = "data", port = 443, priority = 120 }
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
  virtual_network_name = azurerm_virtual_network.tier[each.value.network].name
  address_prefix       = each.value.cidr
  delegation           = each.value.delegation
  tags                 = local.tags

  allow_inbound = {
    for name, flow in local.flows : name => {
      priority = flow.priority
      port     = flow.port
      peer     = local.subnets[flow.from].cidr
    } if flow.to == each.key
  }

  allow_outbound = {
    for name, flow in local.flows : name => {
      priority = flow.priority
      port     = flow.port
      peer     = local.subnets[flow.to].cidr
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
