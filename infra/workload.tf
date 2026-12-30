data "azurerm_client_config" "current" {}

# Web app, SQL server and vault names must be unique across all of Azure.
resource "random_string" "suffix" {
  length  = 6
  upper   = false
  special = false
}

locals {
  suffix     = random_string.suffix.result
  setup_open = var.setup_ip != null
}

# The app signs in to the database and vault as this identity, so there is no
# password or key to store, leak or rotate.
resource "azurerm_user_assigned_identity" "app" {
  name                = "id-${var.prefix}-app"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  tags                = local.tags
}

# --- Database ---------------------------------------------------------------

resource "azurerm_mssql_server" "lab" {
  name                          = "sql-${var.prefix}-${local.suffix}"
  location                      = azurerm_resource_group.lab.location
  resource_group_name           = azurerm_resource_group.lab.name
  version                       = "12.0"
  minimum_tls_version           = "1.2"
  public_network_access_enabled = local.setup_open
  tags                          = local.tags

  # Proxy keeps all traffic on port 1433. Redirect would need 1433-65535 open.
  connection_policy = "Proxy"

  # Whoever runs Terraform becomes the administrator. SQL passwords are off.
  azuread_administrator {
    login_username              = "lab-admin"
    object_id                   = data.azurerm_client_config.current.object_id
    tenant_id                   = data.azurerm_client_config.current.tenant_id
    azuread_authentication_only = true
  }
}

resource "azurerm_mssql_database" "lab" {
  name                 = "sqldb-${var.prefix}"
  server_id            = azurerm_mssql_server.lab.id
  sku_name             = "Basic"
  max_size_gb          = 2
  storage_account_type = "Local"
  tags                 = local.tags
}

resource "azurerm_mssql_firewall_rule" "setup" {
  count = local.setup_open ? 1 : 0

  name             = "temporary-setup"
  server_id        = azurerm_mssql_server.lab.id
  start_ip_address = var.setup_ip
  end_ip_address   = var.setup_ip
}

# --- Key Vault --------------------------------------------------------------

# Empty for now, because nothing in this phase needs a secret.
resource "azurerm_key_vault" "lab" {
  name                          = "kv-${var.prefix}-${local.suffix}"
  location                      = azurerm_resource_group.lab.location
  resource_group_name           = azurerm_resource_group.lab.name
  tenant_id                     = data.azurerm_client_config.current.tenant_id
  sku_name                      = "standard"
  rbac_authorization_enabled    = true
  public_network_access_enabled = false
  purge_protection_enabled      = true
  soft_delete_retention_days    = 7
  tags                          = local.tags

  network_acls {
    default_action = "Deny"
    bypass         = "None"
  }
}

# Read secrets only. The app cannot create, change or delete them.
resource "azurerm_role_assignment" "app_reads_vault" {
  scope                = azurerm_key_vault.lab.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.app.principal_id
  principal_type       = "ServicePrincipal"
}

# --- Web app ----------------------------------------------------------------

resource "azurerm_service_plan" "lab" {
  name                = "asp-${var.prefix}"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  os_type             = "Linux"
  sku_name            = "B1" # Cheapest tier that supports private networking.
  tags                = local.tags
}

resource "azurerm_linux_web_app" "lab" {
  name                          = "app-${var.prefix}-${local.suffix}"
  location                      = azurerm_resource_group.lab.location
  resource_group_name           = azurerm_resource_group.lab.name
  service_plan_id               = azurerm_service_plan.lab.id
  virtual_network_subnet_id     = module.segment["runtime"].subnet_id
  public_network_access_enabled = local.setup_open
  https_only                    = true
  tags                          = local.tags

  # Deployments must use an Entra sign-in instead of a publishing password.
  ftp_publish_basic_authentication_enabled       = false
  webdeploy_publish_basic_authentication_enabled = false

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.app.id]
  }

  site_config {
    app_command_line                  = "node server.js"
    ftps_state                        = "Disabled"
    health_check_path                 = "/health"
    health_check_eviction_time_in_min = 2
    http2_enabled                     = true
    minimum_tls_version               = "1.2"

    # Send all outbound traffic through the runtime subnet and its deny rules.
    vnet_route_all_enabled = true

    # Applies to the app and to its deployment site.
    ip_restriction_default_action     = "Deny"
    scm_ip_restriction_default_action = "Deny"

    dynamic "ip_restriction" {
      for_each = local.setup_open ? [var.setup_ip] : []

      content {
        name       = "temporary-setup"
        action     = "Allow"
        priority   = 100
        ip_address = "${ip_restriction.value}/32"
      }
    }

    dynamic "scm_ip_restriction" {
      for_each = local.setup_open ? [var.setup_ip] : []

      content {
        name       = "temporary-setup"
        action     = "Allow"
        priority   = 100
        ip_address = "${scm_ip_restriction.value}/32"
      }
    }

    application_stack {
      node_version = "22-lts"
    }
  }

  # Kept on the app itself for now. Phase 4 sends logs to a central workspace.
  logs {
    detailed_error_messages = true
    failed_request_tracing  = true

    http_logs {
      file_system {
        retention_in_days = 7
        retention_in_mb   = 35
      }
    }
  }

  # None of these are secret.
  app_settings = {
    AZURE_CLIENT_ID                = azurerm_user_assigned_identity.app.client_id
    KEY_VAULT_URL                  = azurerm_key_vault.lab.vault_uri
    SQL_SERVER                     = azurerm_mssql_server.lab.fully_qualified_domain_name
    SQL_DATABASE                   = azurerm_mssql_database.lab.name
    SCM_DO_BUILD_DURING_DEPLOYMENT = "false"
  }
}
