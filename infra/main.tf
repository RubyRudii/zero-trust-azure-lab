locals {
  tags = merge({
    project    = "zero-trust-azure-lab"
    managed_by = "terraform"
  }, var.tags)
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
