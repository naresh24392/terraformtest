# terraform block (azure provider)
terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "=4.1.0"
    }
  }
  backend "azurerm" {
    resource_group_name  = "terraformstaterg"
    storage_account_name = "horsemenstorage"
    container_name       = "tfstate"
    key                  = "terraform.tfstate"
  }
}

# resource group
resource "azurerm_resource_group" "horsemen" {
  name     = "horsemen-resources"
  location = "West Europe"
}

# provider block (credentials for azure)
provider "azurerm" {
  features {}
  tenant_id       = var.tenant_id
  client_id       = var.client_id
  client_secret   = var.client_secret
  subscription_id = var.subscription_id
}

# vnet
resource "azurerm_virtual_network" "horsemenvnet" {
  name                = "horsemen-network"
  resource_group_name = azurerm_resource_group.horsemen.name
  location            = azurerm_resource_group.horsemen.location
  address_space       = ["10.254.0.0/16"]
}

# subnet
resource "azurerm_subnet" "horsemensnet" {
  name                 = "horsemen"
  resource_group_name  = azurerm_resource_group.horsemen.name
  virtual_network_name = azurerm_virtual_network.horsemenvnet.name
  address_prefixes     = ["10.254.0.0/24"]
}

# public IP
resource "azurerm_public_ip" "horsemenpup" {
  name                = "horsemen-pip"
  resource_group_name = azurerm_resource_group.horsemen.name
  location            = azurerm_resource_group.horsemen.location
  allocation_method   = "Static"
}

# since these variables are re-used - a locals block makes this more maintainable
locals {
  backend_address_pool_name      = "${azurerm_virtual_network.horsemenvnet.name}-beap"
  frontend_port_name             = "${azurerm_virtual_network.horsemenvnet.name}-feport"
  frontend_ip_configuration_name = "${azurerm_virtual_network.horsemenvnet.name}-feip"
  http_setting_name              = "${azurerm_virtual_network.horsemenvnet.name}-be-htst"
  listener_name                  = "${azurerm_virtual_network.horsemenvnet.name}-httplstn"
  request_routing_rule_name      = "${azurerm_virtual_network.horsemenvnet.name}-rqrt"
  redirect_configuration_name    = "${azurerm_virtual_network.horsemenvnet.name}-rdrcfg"
}

# application gateway
resource "azurerm_application_gateway" "network" {
  name                = "horsemen-appgateway"
  resource_group_name = azurerm_resource_group.horsemen.name
  location            = azurerm_resource_group.horsemen.location

  sku {
    name     = "Standard_v2"
    tier     = "Standard_v2"
    capacity = 2
  }

  gateway_ip_configuration {
    name      = "my-gateway-ip-configuration"
    subnet_id = azurerm_subnet.horsemensnet.id
  }

  frontend_port {
    name = local.frontend_port_name
    port = 80
  }

  frontend_ip_configuration {
    name                 = local.frontend_ip_configuration_name
    public_ip_address_id = azurerm_public_ip.horsemenpup.id
  }

  backend_address_pool {
    name = local.backend_address_pool_name
  }

  backend_http_settings {
    name                  = local.http_setting_name
    cookie_based_affinity = "Disabled"
    path                  = "/path1/"
    port                  = 80
    protocol              = "Http"
    request_timeout       = 60
  }

  http_listener {
    name                           = local.listener_name
    frontend_ip_configuration_name = local.frontend_ip_configuration_name
    frontend_port_name             = local.frontend_port_name
    protocol                       = "Http"
  }

  request_routing_rule {
    name                       = local.request_routing_rule_name
    priority                   = 9
    rule_type                  = "Basic"
    http_listener_name         = local.listener_name
    backend_address_pool_name  = local.backend_address_pool_name
    backend_http_settings_name = local.http_setting_name
  }
}

# Kubernetes service
resource "azurerm_kubernetes_cluster" "horsemen" {
  name                = "horsemen-aks1"
  location            = azurerm_resource_group.horsemen.location
  resource_group_name = azurerm_resource_group.horsemen.name
  dns_prefix          = "horsemenaks1"

  default_node_pool {
    name       = "default"
    node_count = 1
    vm_size    = "Standard_D2_v2"
  }

  identity {
    type = "SystemAssigned"
  }

  tags = {
    Environment = "Production"
  }
}

# Container Registry
resource "azurerm_container_registry" "acr" {
  name                = "HorsemenRegistry"
  resource_group_name = azurerm_resource_group.horsemen.name
  location            = azurerm_resource_group.horsemen.location
  sku                 = "Standard"
}

# azure postgresql database
resource "azurerm_postgresql_flexible_server" "horsemen" {
  name                = "horsemen-psqlflexserver"
  location            = azurerm_resource_group.horsemen.location
  resource_group_name = azurerm_resource_group.horsemen.name

  administrator_login    = "psqladmin"
  administrator_password = var.db_admin_password

  version  = "15"
  sku_name = "B_Standard_B1ms" # correct name (B-series flexible server)

  storage_mb                   = 32768
  backup_retention_days        = 7
  geo_redundant_backup_enabled = true
  auto_grow_enabled            = true

  # high_availability {
  #   mode = "Disabled"
  # }

  lifecycle {
    ignore_changes = [
      zone
    ]
  }
}

resource "azurerm_postgresql_flexible_server_database" "pgdb" {
  name      = "myappdb"
  server_id = azurerm_postgresql_flexible_server.horsemen.id
  charset   = "UTF8"
  collation = "en_US.utf8"
}

