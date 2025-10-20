# =====================================================
# Azure Transaction Data Processing Platform (ATDPP)
# Terraform Configuration - Production-Ready Infrastructure
# =====================================================

terraform {
  required_version = ">= 1.0"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.1"
    }
  }
}

provider "azurerm" {
  features {
    key_vault {
      purge_soft_delete_on_destroy    = true
      recover_soft_deleted_key_vaults = true
    }
    resource_group {
      prevent_deletion_if_contains_resources = false
    }
  }
}

# =====================================================
# Data Sources
# =====================================================
data "azurerm_client_config" "current" {}

data "azurerm_resource_group" "main" {
  name = var.resource_group_name
}

# =====================================================
# Random Suffix
# =====================================================
resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

# =====================================================
# Local Variables
# =====================================================
locals {
  resource_prefix = "atdpp-${var.environment}-${random_string.suffix.result}"
  
  common_tags = merge(var.tags, {
    Environment = var.environment
    Project     = "ATDPP"
    ManagedBy   = "Terraform"
  })
}

# =====================================================
# Key Vault
# =====================================================
resource "azurerm_key_vault" "main" {
  name                = "kv-${local.resource_prefix}"
  location            = var.location
  resource_group_name = data.azurerm_resource_group.main.name
  tenant_id           = data.azurerm_client_config.current.tenant_id
  sku_name            = "standard"

  enabled_for_deployment          = true
  enabled_for_template_deployment = true
  enabled_for_disk_encryption     = true
  enable_rbac_authorization       = true
  soft_delete_retention_days      = 90
  purge_protection_enabled        = var.environment == "prod"

  network_acls {
    default_action = var.enable_private_endpoints ? "Deny" : "Allow"
    bypass         = "AzureServices"
  }

  tags = local.common_tags
}

# =====================================================
# Storage Account
# =====================================================
resource "azurerm_storage_account" "main" {
  name                = "st${replace(local.resource_prefix, "-", "")}"
  resource_group_name = data.azurerm_resource_group.main.name
  location            = var.location

  account_tier             = "Standard"
  account_replication_type = var.environment == "prod" ? "ZRS" : "LRS"
  account_kind             = "StorageV2"
  access_tier              = "Hot"

  https_traffic_only_enabled = true
  min_tls_version           = "TLS1_2"
  allow_nested_items_to_be_public = false
  shared_access_key_enabled = true

  network_rules {
    default_action = var.enable_private_endpoints ? "Deny" : "Allow"
    bypass         = ["AzureServices"]
  }

  blob_properties {
    versioning_enabled = var.environment == "prod"
    
    delete_retention_policy {
      days = var.environment == "prod" ? 30 : 7
    }
    
    container_delete_retention_policy {
      days = var.environment == "prod" ? 30 : 7
    }
  }

  tags = local.common_tags
}

# Storage Containers
resource "azurerm_storage_container" "containers" {
  for_each = toset([
    "raw-transactions",
    "processed-transactions", 
    "fraud-alerts",
    "ml-models",
    "reports",
    "archive"
  ])

  name                  = each.value
  storage_account_name  = azurerm_storage_account.main.name
  container_access_type = "private"
}

# =====================================================
# Event Hub Namespace
# =====================================================
resource "azurerm_eventhub_namespace" "main" {
  name                = "eh-${local.resource_prefix}"
  location            = var.location
  resource_group_name = data.azurerm_resource_group.main.name
  sku                 = var.environment == "prod" ? "Standard" : "Basic"
  capacity            = var.environment == "prod" ? 10 : 2

  auto_inflate_enabled     = var.environment == "prod"
  maximum_throughput_units = var.environment == "prod" ? 20 : 2
  zone_redundant          = var.environment == "prod"
  minimum_tls_version     = "1.2"
  public_network_access_enabled = !var.enable_private_endpoints

  tags = local.common_tags
}

# Event Hubs
resource "azurerm_eventhub" "hubs" {
  for_each = {
    transactions     = { partitions = 8, retention = 7 }
    fraud-alerts     = { partitions = 4, retention = 3 }
    customer-events  = { partitions = 4, retention = 1 }
  }

  name                = each.key
  namespace_name      = azurerm_eventhub_namespace.main.name
  resource_group_name = data.azurerm_resource_group.main.name
  partition_count     = each.value.partitions
  message_retention   = each.value.retention
}

# =====================================================
# Cosmos DB
# =====================================================
resource "azurerm_cosmosdb_account" "main" {
  name                = "cosmos-${local.resource_prefix}"
  location            = var.location
  resource_group_name = data.azurerm_resource_group.main.name
  offer_type          = "Standard"
  kind                = "GlobalDocumentDB"

  consistency_policy {
    consistency_level = "Session"
  }

  geo_location {
    location          = var.location
    failover_priority = 0
    zone_redundant    = var.environment == "prod"
  }

  enable_automatic_failover = var.environment == "prod"
  public_network_access_enabled = !var.enable_private_endpoints
  network_acl_bypass_for_azure_services = true

  backup {
    type                = "Periodic"
    interval_in_minutes = var.environment == "prod" ? 240 : 1440
    retention_in_hours  = var.environment == "prod" ? 720 : 168
    storage_redundancy  = var.environment == "prod" ? "Geo" : "Local"
  }

  tags = local.common_tags
}

# Cosmos DB Database
resource "azurerm_cosmosdb_sql_database" "main" {
  name                = "TransactionDB"
  resource_group_name = data.azurerm_resource_group.main.name
  account_name        = azurerm_cosmosdb_account.main.name
  throughput          = var.environment == "prod" ? 4000 : 1000
}

# Cosmos DB Containers
resource "azurerm_cosmosdb_sql_container" "containers" {
  for_each = {
    transactions      = { partition_key = "/customer_id", throughput = 2000 }
    fraud-scores      = { partition_key = "/transaction_id", throughput = 1000 }
    customer-profiles = { partition_key = "/customer_id", throughput = 1000 }
  }

  name                = each.key
  resource_group_name = data.azurerm_resource_group.main.name
  account_name        = azurerm_cosmosdb_account.main.name
  database_name       = azurerm_cosmosdb_sql_database.main.name
  partition_key_path  = each.value.partition_key
  throughput          = each.value.throughput

  indexing_policy {
    indexing_mode = "consistent"

    included_path {
      path = "/*"
    }
  }
}

# =====================================================
# SQL Server and Database
# =====================================================
resource "azurerm_mssql_server" "main" {
  name                = "sql-${local.resource_prefix}"
  resource_group_name = data.azurerm_resource_group.main.name
  location            = var.location
  version             = "12.0"

  administrator_login          = var.sql_admin_username
  administrator_login_password = var.sql_admin_password
  minimum_tls_version         = "1.2"
  public_network_access_enabled = !var.enable_private_endpoints

  tags = local.common_tags
}

resource "azurerm_mssql_database" "main" {
  name           = "TransactionDB"
  server_id      = azurerm_mssql_server.main.id
  collation      = "SQL_Latin1_General_CP1_CI_AS"
  max_size_gb    = var.environment == "prod" ? 250 : 30
  sku_name       = var.environment == "prod" ? "S2" : "S1"
  zone_redundant = var.environment == "prod"
  read_scale     = var.environment == "prod"

  tags = local.common_tags
}

# SQL Server Firewall Rule
resource "azurerm_mssql_firewall_rule" "azure_services" {
  name             = "AllowAzureServices"
  server_id        = azurerm_mssql_server.main.id
  start_ip_address = "0.0.0.0"
  end_ip_address   = "0.0.0.0"
}

# =====================================================
# Log Analytics Workspace
# =====================================================
resource "azurerm_log_analytics_workspace" "main" {
  name                = "log-${local.resource_prefix}"
  location            = var.location
  resource_group_name = data.azurerm_resource_group.main.name
  sku                 = "PerGB2018"
  retention_in_days   = var.environment == "prod" ? 90 : 30
  daily_quota_gb      = var.environment == "prod" ? 10 : 1

  tags = local.common_tags
}

# =====================================================
# Application Insights
# =====================================================
resource "azurerm_application_insights" "main" {
  name                = "ai-${local.resource_prefix}"
  location            = var.location
  resource_group_name = data.azurerm_resource_group.main.name
  workspace_id        = azurerm_log_analytics_workspace.main.id
  application_type    = "web"

  tags = local.common_tags
}

# =====================================================
# Stream Analytics Job
# =====================================================
resource "azurerm_stream_analytics_job" "main" {
  name                = "asa-${local.resource_prefix}"
  resource_group_name = data.azurerm_resource_group.main.name
  location            = var.location
  compatibility_level = "1.2"
  data_locale         = "en-US"
  events_late_arrival_max_delay_in_seconds = 5
  events_out_of_order_max_delay_in_seconds = 0
  events_out_of_order_policy               = "Adjust"
  output_error_policy                      = "Stop"
  streaming_units                          = var.environment == "prod" ? 6 : 3
  content_storage_policy                   = "SystemAccount"
  job_type                                 = "Cloud"

  tags = local.common_tags
}

# =====================================================
# Data Factory
# =====================================================
resource "azurerm_data_factory" "main" {
  name                = "adf-${local.resource_prefix}"
  location            = var.location
  resource_group_name = data.azurerm_resource_group.main.name
  public_network_enabled = !var.enable_private_endpoints

  identity {
    type = "SystemAssigned"
  }

  global_parameter {
    name  = "environment"
    type  = "String"
    value = var.environment
  }

  tags = local.common_tags
}

# =====================================================
# Synapse Analytics Workspace
# =====================================================
resource "azurerm_synapse_workspace" "main" {
  name                = "synapse-${local.resource_prefix}"
  resource_group_name = data.azurerm_resource_group.main.name
  location            = var.location

  storage_data_lake_gen2_filesystem_id = azurerm_storage_data_lake_gen2_filesystem.synapse.id
  sql_administrator_login              = var.sql_admin_username
  sql_administrator_login_password     = var.sql_admin_password
  managed_virtual_network_enabled      = true
  public_network_access_enabled        = !var.enable_private_endpoints
  managed_resource_group_name          = "rg-synapse-${local.resource_prefix}-managed"

  identity {
    type = "SystemAssigned"
  }

  tags = local.common_tags
}

# Synapse Filesystem
resource "azurerm_storage_data_lake_gen2_filesystem" "synapse" {
  name               = "synapse"
  storage_account_id = azurerm_storage_account.main.id
}

# Synapse SQL Pool
resource "azurerm_synapse_sql_pool" "main" {
  name                 = "TransactionDW"
  synapse_workspace_id = azurerm_synapse_workspace.main.id
  sku_name             = var.environment == "prod" ? "DW200c" : "DW100c"
  create_mode          = "Default"
  collation            = "SQL_Latin1_General_CP1_CI_AS"

  tags = local.common_tags
}

# Synapse Spark Pool
resource "azurerm_synapse_spark_pool" "main" {
  name                 = "TransactionSpark"
  synapse_workspace_id = azurerm_synapse_workspace.main.id
  node_size_family     = "MemoryOptimized"
  node_size            = var.environment == "prod" ? "Large" : "Medium"
  node_count           = var.environment == "prod" ? 5 : 3

  auto_scale {
    max_node_count = var.environment == "prod" ? 10 : 5
    min_node_count = var.environment == "prod" ? 3 : 3
  }

  auto_pause {
    delay_in_minutes = 15
  }

  spark_version = "3.4"

  library_requirement {
    content  = "numpy\npandas\nscikit-learn\nmlflow"
    filename = "requirements.txt"
  }

  tags = local.common_tags
}

# =====================================================
# Machine Learning Workspace
# =====================================================
resource "azurerm_machine_learning_workspace" "main" {
  name                    = "ml-${local.resource_prefix}"
  location                = var.location
  resource_group_name     = data.azurerm_resource_group.main.name
  application_insights_id = azurerm_application_insights.main.id
  key_vault_id           = azurerm_key_vault.main.id
  storage_account_id     = azurerm_storage_account.main.id
  public_network_access_enabled = !var.enable_private_endpoints
  high_business_impact   = var.environment == "prod"

  identity {
    type = "SystemAssigned"
  }

  tags = local.common_tags
}