# A segment is a subnet that starts fully closed. Callers can only add
# specific allow rules; the two deny rules below are not configurable.

resource "azurerm_subnet" "this" {
  name                 = "snet-${var.name}"
  resource_group_name  = var.resource_group_name
  virtual_network_name = var.virtual_network_name
  address_prefixes     = [var.address_prefix]

  # Remove the internet access Azure otherwise gives to new subnets.
  default_outbound_access_enabled = false

  # By default, private endpoints ignore security groups. This makes them obey.
  private_endpoint_network_policies = "Enabled"

  dynamic "delegation" {
    for_each = var.delegation == null ? [] : [var.delegation]

    content {
      name = "delegation"

      service_delegation {
        name    = delegation.value
        actions = ["Microsoft.Network/virtualNetworks/subnets/action"]
      }
    }
  }
}

resource "azurerm_network_security_group" "this" {
  name                = "nsg-${var.name}"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_network_security_rule" "allow_inbound" {
  for_each = var.allow_inbound

  name                        = "allow-in-${each.key}"
  resource_group_name         = var.resource_group_name
  network_security_group_name = azurerm_network_security_group.this.name
  direction                   = "Inbound"
  access                      = "Allow"
  priority                    = each.value.priority
  protocol                    = "Tcp"
  source_address_prefix       = each.value.peer
  source_port_range           = "*"
  destination_address_prefix  = var.address_prefix
  destination_port_range      = tostring(each.value.port)
}

resource "azurerm_network_security_rule" "allow_outbound" {
  for_each = var.allow_outbound

  name                        = "allow-out-${each.key}"
  resource_group_name         = var.resource_group_name
  network_security_group_name = azurerm_network_security_group.this.name
  direction                   = "Outbound"
  access                      = "Allow"
  priority                    = each.value.priority
  protocol                    = "Tcp"
  source_address_prefix       = var.address_prefix
  source_port_range           = "*"
  destination_address_prefix  = each.value.peer
  destination_port_range      = tostring(each.value.port)
}

# Azure's built-in rules allow all traffic between peered networks (priority
# 65000). 4096 is the last custom priority, so this runs after the allow rules
# above and before Azure's built-in ones.
resource "azurerm_network_security_rule" "deny_all" {
  for_each = toset(["Inbound", "Outbound"])

  name                        = "deny-all-${lower(each.key)}"
  resource_group_name         = var.resource_group_name
  network_security_group_name = azurerm_network_security_group.this.name
  direction                   = each.key
  access                      = "Deny"
  priority                    = 4096
  protocol                    = "*"
  source_address_prefix       = "*"
  source_port_range           = "*"
  destination_address_prefix  = "*"
  destination_port_range      = "*"
}

resource "azurerm_subnet_network_security_group_association" "this" {
  subnet_id                 = azurerm_subnet.this.id
  network_security_group_id = azurerm_network_security_group.this.id

  # Attach the group only once its rules exist.
  depends_on = [
    azurerm_network_security_rule.allow_inbound,
    azurerm_network_security_rule.allow_outbound,
    azurerm_network_security_rule.deny_all,
  ]
}
