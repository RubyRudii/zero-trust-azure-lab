# Checks that the workload is private, passwordless and only ever opened to one
# address. Runs against mocked providers, so it needs no Azure account.

mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = {
      object_id = "00000000-0000-0000-0000-000000000001"
      tenant_id = "00000000-0000-0000-0000-000000000002"
    }
  }
}

mock_provider "random" {}

run "everything_is_private_by_default" {
  command = plan

  assert {
    condition     = azurerm_mssql_server.lab.public_network_access_enabled == false
    error_message = "The SQL server must not be public."
  }

  assert {
    condition     = length(azurerm_mssql_firewall_rule.setup) == 0
    error_message = "The SQL server must have no firewall openings."
  }

  assert {
    condition     = azurerm_linux_web_app.lab.public_network_access_enabled == false
    error_message = "The web app must not be public."
  }

  assert {
    condition     = azurerm_key_vault.lab.public_network_access_enabled == false
    error_message = "The vault must not be public."
  }
}

run "passwords_are_disabled" {
  command = plan

  assert {
    condition     = azurerm_mssql_server.lab.azuread_administrator[0].azuread_authentication_only == true
    error_message = "SQL must accept Entra sign-ins only."
  }

  assert {
    condition = (
      azurerm_linux_web_app.lab.ftp_publish_basic_authentication_enabled == false &&
      azurerm_linux_web_app.lab.webdeploy_publish_basic_authentication_enabled == false
    )
    error_message = "Publishing passwords must be off."
  }
}

run "app_can_only_read_secrets" {
  command = plan

  assert {
    condition     = azurerm_role_assignment.app_reads_vault.role_definition_name == "Key Vault Secrets User"
    error_message = "The app must hold only the read-only secrets role."
  }
}

run "app_traffic_goes_through_the_network_rules" {
  command = plan

  assert {
    condition     = azurerm_linux_web_app.lab.site_config[0].vnet_route_all_enabled == true
    error_message = "All outbound app traffic must use the runtime subnet."
  }

  assert {
    condition     = azurerm_mssql_server.lab.connection_policy == "Proxy"
    error_message = "SQL must use the Proxy policy, which needs only port 1433."
  }
}

run "setup_opens_one_address_only" {
  command = plan

  variables {
    setup_ip = "203.0.113.7"
  }

  assert {
    condition = (
      azurerm_mssql_firewall_rule.setup[0].start_ip_address == "203.0.113.7" &&
      azurerm_mssql_firewall_rule.setup[0].end_ip_address == "203.0.113.7"
    )
    error_message = "Setup must open SQL to a single address."
  }

  assert {
    condition = (
      azurerm_linux_web_app.lab.site_config[0].ip_restriction_default_action == "Deny" &&
      azurerm_linux_web_app.lab.site_config[0].scm_ip_restriction_default_action == "Deny" &&
      [for r in azurerm_linux_web_app.lab.site_config[0].ip_restriction : r.ip_address] == ["203.0.113.7/32"] &&
      [for r in azurerm_linux_web_app.lab.site_config[0].scm_ip_restriction : r.ip_address] == ["203.0.113.7/32"]
    )
    error_message = "Setup must open the web app to a single address."
  }

  assert {
    condition     = azurerm_key_vault.lab.public_network_access_enabled == false
    error_message = "The vault must stay private during setup."
  }
}

run "rejects_opening_sql_to_all_of_azure" {
  command = plan

  variables {
    setup_ip = "0.0.0.0"
  }

  expect_failures = [var.setup_ip]
}

run "rejects_an_address_range" {
  command = plan

  variables {
    setup_ip = "203.0.113.0/24"
  }

  expect_failures = [var.setup_ip]
}
