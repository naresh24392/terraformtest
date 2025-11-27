terraform {
  backend "azurerm" {
    resource_group_name  = "terraformstaterg"
    storage_account_name = "horsemenstorage"
    container_name       = "tfstate"
    key                  = "terraform.tfstate"
  }
}
