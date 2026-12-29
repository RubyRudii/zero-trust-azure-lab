terraform {
  # 1.7+ is needed for mock providers, which let the tests run without Azure.
  required_version = ">= 1.7.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.55"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

# The subscription comes from the ARM_SUBSCRIPTION_ID environment variable,
# so no account details are stored in the repo.
provider "azurerm" {
  features {
    key_vault {
      # Purge protection blocks early purging, so destroy must not attempt it.
      purge_soft_delete_on_destroy = false
    }
  }
}
