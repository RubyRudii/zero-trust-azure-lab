# Checks the security policy against a mocked Azure provider.
# Needs no Azure account and creates nothing. Run with: terraform test

mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = {
      object_id = "00000000-0000-0000-0000-000000000001"
      tenant_id = "00000000-0000-0000-0000-000000000002"
    }
  }
}

mock_provider "random" {}

run "every_segment_denies_by_default" {
  command = plan

  assert {
    condition = alltrue([
      for segment in module.segment : alltrue([
        for direction in ["Inbound", "Outbound"] : length([
          for r in segment.rules : r
          if r.direction == direction && r.access == "Deny" && r.priority == 4096
          && r.protocol == "*" && r.source == "*" && r.destination == "*" && r.port == "*"
        ]) == 1
      ])
    ])
    error_message = "Every segment needs a deny-all rule in both directions."
  }
}

run "no_allow_rule_uses_wildcards" {
  command = plan

  assert {
    condition = alltrue(flatten([
      for segment in module.segment : [
        for r in segment.rules :
        can(cidrhost(r.source, 0)) && can(cidrhost(r.destination, 0)) && can(tonumber(r.port)) && r.protocol == "Tcp"
        if r.access == "Allow"
      ]
    ]))
    error_message = "Allow rules must name an exact source, destination and port."
  }
}

run "data_tier_accepts_only_the_app_runtime" {
  command = plan

  assert {
    condition = toset([
      for r in module.segment["data"].rules : "${r.source}:${r.port}"
      if r.access == "Allow" && r.direction == "Inbound"
    ]) == toset(["10.20.2.0/24:1433", "10.20.2.0/24:443"])
    error_message = "Only the app runtime may reach the data tier, for SQL and Key Vault."
  }

  assert {
    condition = length([
      for r in module.segment["data"].rules : r
      if r.access == "Allow" && r.direction == "Outbound"
    ]) == 0
    error_message = "The data tier must not start connections."
  }
}

run "nothing_can_connect_into_management" {
  command = plan

  assert {
    condition = length([
      for r in module.segment["hub"].rules : r
      if r.access == "Allow" && r.direction == "Inbound"
    ]) == 0
    error_message = "The management segment must accept no inbound connections."
  }
}

run "management_has_no_path_to_data" {
  command = plan

  assert {
    condition = length([
      for p in local.peerings : p if contains([p.from, p.to], "hub") && contains([p.from, p.to], "data")
    ]) == 0
    error_message = "The hub and data networks must not be peered."
  }
}

run "no_implicit_internet_access" {
  command = plan

  assert {
    condition     = alltrue([for segment in module.segment : segment.default_outbound_access_enabled == false])
    error_message = "Azure's default outbound internet access must be off."
  }
}

run "rejects_duplicate_address_spaces" {
  command = plan

  variables {
    address_spaces = {
      hub  = "10.10.0.0/16"
      app  = "10.10.0.0/16"
      data = "10.30.0.0/16"
    }
  }

  expect_failures = [var.address_spaces]
}
