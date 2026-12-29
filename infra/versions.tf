terraform {
  # 1.7+ is needed for mock providers, which let the tests run without Azure.
  required_version = ">= 1.7.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.55"
    }
  }
}

# The subscription comes from the ARM_SUBSCRIPTION_ID environment variable,
# so no account details are stored in the repo.
provider "azurerm" {
  features {}
}
