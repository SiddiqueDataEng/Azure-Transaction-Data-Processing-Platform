# =====================================================
# Azure Transaction Data Processing Platform (ATDPP)
# Terraform Outputs
# =====================================================

# =====================================================
# Resource Group Information
# =====================================================
output "resource_group_name" {
  description = "Name of the resource group"
  value       = data.azurerm_resource_group.main.name
}

output "resource_group_location" {
  description = "Location of the resource group"
  value       = data.azurerm_resource_group.main.location
}

# =====================================================
# Key Vault
# =====================================================
output "key_vault_id" {
  description = "ID of the Key Vault"
  value       = azurerm_key_vault.main.id
}

output "key_vault_name" {
  description = "Name of the Key Vault"
  value       = azurerm_key_vault.main.name
}

output "key_vault_uri" {
  description = "URI of the Key Vault"
  value       = azurerm_key_vault.main.vault_uri
}

# =====================================================
# Storage Account
# =====================================================
output "storage_account_id" {
  description = "ID of the storage account"
  value       = azurerm_storage_account.main.id
}

output "storage_account_name" {
  description = "Name of the storage account"
  value       = azurerm_storage_account.main.name
}

output "storage_account_primary_blob_endpoint" {
  description = "Primary blob endpoint of the storage account"
  value       = azurerm_storage_account.main.primary_blob_endpoint
}

output "storage_account_primary_dfs_endpoint" {
  description = "Primary DFS endpoint of the storage account"
  value       = azurerm_storage_account.main.primary_dfs_endpoint
}

output "storage_containers" {
  description = "List of storage container names"
  value       = keys(azurerm_storage_container.containers)
}

# =====================================================
# Event Hub
# =====================================================
output "eventhub_namespace_id" {
  description = "ID of the Event Hub namespace"
  value       = azurerm_eventhub_namespace.main.id
}

output "eventhub_namespace_name" {
  description = "Name of the Event Hub namespace"
  value       = azurerm_eventhub_namespace.main.name
}

output "eventhub_connection_string" {
  description = "Event Hub namespace connection string"
  value       = azurerm_eventhub_namespace.main.default_primary_connection_string
  sensitive   = true
}

output "eventhub_names" {
  description = "List of Event Hub names"
  value       = keys(azurerm_eventhub.hubs)
}

# =====================================================
# Cosmos DB
# =====================================================
output "cosmosdb_account_id" {
  description = "ID of the Cosmos DB account"
  value       = azurerm_cosmosdb_account.main.id
}

output "cosmosdb_account_name" {
  description = "Name of the Cosmos DB account"
  value       = azurerm_cosmosdb_account.main.name
}

output "cosmosdb_endpoint" {
  description = "Cosmos DB account endpoint"
  value       = azurerm_cosmosdb_account.main.endpoint
}

output "cosmosdb_primary_key" {
  description = "Cosmos DB primary key"
  value       = azurerm_cosmosdb_account.main.primary_key
  sensitive   = true
}

output "cosmosdb_database_name" {
  description = "Name of the Cosmos DB database"
  value       = azurerm_cosmosdb_sql_database.main.name
}

output "cosmosdb_container_names" {
  description = "List of Cosmos DB container names"
  value       = keys(azurerm_cosmosdb_sql_container.containers)
}

# =====================================================
# SQL Server and Database
# =====================================================
output "sql_server_id" {
  description = "ID of the SQL Server"
  value       = azurerm_mssql_server.main.id
}

output "sql_server_name" {
  description = "Name of the SQL Server"
  value       = azurerm_mssql_server.main.name
}

output "sql_server_fqdn" {
  description = "Fully qualified domain name of the SQL Server"
  value       = azurerm_mssql_server.main.fully_qualified_domain_name
}

output "sql_database_id" {
  description = "ID of the SQL Database"
  value       = azurerm_mssql_database.main.id
}

output "sql_database_name" {
  description = "Name of the SQL Database"
  value       = azurerm_mssql_database.main.name
}

output "sql_connection_string" {
  description = "SQL Database connection string"
  value       = "Server=tcp:${azurerm_mssql_server.main.fully_qualified_domain_name},1433;Initial Catalog=${azurerm_mssql_database.main.name};Persist Security Info=False;User ID=${var.sql_admin_username};MultipleActiveResultSets=False;Encrypt=True;TrustServerCertificate=False;Connection Timeout=30;"
  sensitive   = true
}

# =====================================================
# Synapse Analytics
# =====================================================
output "synapse_workspace_id" {
  description = "ID of the Synapse workspace"
  value       = azurerm_synapse_workspace.main.id
}

output "synapse_workspace_name" {
  description = "Name of the Synapse workspace"
  value       = azurerm_synapse_workspace.main.name
}

output "synapse_workspace_web_url" {
  description = "Web URL of the Synapse workspace"
  value       = "https://${azurerm_synapse_workspace.main.name}.dev.azuresynapse.net"
}

output "synapse_sql_pool_name" {
  description = "Name of the Synapse SQL pool"
  value       = azurerm_synapse_sql_pool.main.name
}

output "synapse_spark_pool_name" {
  description = "Name of the Synapse Spark pool"
  value       = azurerm_synapse_spark_pool.main.name
}

# =====================================================
# Data Factory
# =====================================================
output "data_factory_id" {
  description = "ID of the Data Factory"
  value       = azurerm_data_factory.main.id
}

output "data_factory_name" {
  description = "Name of the Data Factory"
  value       = azurerm_data_factory.main.name
}

output "data_factory_identity_principal_id" {
  description = "Principal ID of the Data Factory managed identity"
  value       = azurerm_data_factory.main.identity[0].principal_id
}

# =====================================================
# Stream Analytics
# =====================================================
output "stream_analytics_job_id" {
  description = "ID of the Stream Analytics job"
  value       = azurerm_stream_analytics_job.main.id
}

output "stream_analytics_job_name" {
  description = "Name of the Stream Analytics job"
  value       = azurerm_stream_analytics_job.main.name
}

# =====================================================
# Machine Learning
# =====================================================
output "ml_workspace_id" {
  description = "ID of the Machine Learning workspace"
  value       = azurerm_machine_learning_workspace.main.id
}

output "ml_workspace_name" {
  description = "Name of the Machine Learning workspace"
  value       = azurerm_machine_learning_workspace.main.name
}

output "ml_workspace_discovery_url" {
  description = "Discovery URL of the Machine Learning workspace"
  value       = azurerm_machine_learning_workspace.main.discovery_url
}

# =====================================================
# Monitoring
# =====================================================
output "log_analytics_workspace_id" {
  description = "ID of the Log Analytics workspace"
  value       = azurerm_log_analytics_workspace.main.id
}

output "log_analytics_workspace_name" {
  description = "Name of the Log Analytics workspace"
  value       = azurerm_log_analytics_workspace.main.name
}

output "log_analytics_workspace_key" {
  description = "Primary shared key of the Log Analytics workspace"
  value       = azurerm_log_analytics_workspace.main.primary_shared_key
  sensitive   = true
}

output "application_insights_id" {
  description = "ID of Application Insights"
  value       = azurerm_application_insights.main.id
}

output "application_insights_name" {
  description = "Name of Application Insights"
  value       = azurerm_application_insights.main.name
}

output "application_insights_instrumentation_key" {
  description = "Instrumentation key of Application Insights"
  value       = azurerm_application_insights.main.instrumentation_key
  sensitive   = true
}

output "application_insights_connection_string" {
  description = "Connection string of Application Insights"
  value       = azurerm_application_insights.main.connection_string
  sensitive   = true
}

# =====================================================
# Security and Access
# =====================================================
output "managed_identity_principal_ids" {
  description = "Principal IDs of managed identities"
  value = {
    data_factory = azurerm_data_factory.main.identity[0].principal_id
    synapse      = azurerm_synapse_workspace.main.identity[0].principal_id
    ml_workspace = azurerm_machine_learning_workspace.main.identity[0].principal_id
  }
}

# =====================================================
# Environment Information
# =====================================================
output "environment" {
  description = "Environment name"
  value       = var.environment
}

output "resource_prefix" {
  description = "Resource prefix used for naming"
  value       = local.resource_prefix
}

output "deployment_timestamp" {
  description = "Timestamp of the deployment"
  value       = timestamp()
}

# =====================================================
# Connection Information Summary
# =====================================================
output "connection_summary" {
  description = "Summary of connection information for applications"
  value = {
    environment = var.environment
    region      = var.location
    
    storage = {
      account_name = azurerm_storage_account.main.name
      blob_endpoint = azurerm_storage_account.main.primary_blob_endpoint
      dfs_endpoint = azurerm_storage_account.main.primary_dfs_endpoint
    }
    
    eventhub = {
      namespace = azurerm_eventhub_namespace.main.name
      hubs      = keys(azurerm_eventhub.hubs)
    }
    
    cosmosdb = {
      account_name = azurerm_cosmosdb_account.main.name
      endpoint     = azurerm_cosmosdb_account.main.endpoint
      database     = azurerm_cosmosdb_sql_database.main.name
      containers   = keys(azurerm_cosmosdb_sql_container.containers)
    }
    
    sql = {
      server_name   = azurerm_mssql_server.main.name
      server_fqdn   = azurerm_mssql_server.main.fully_qualified_domain_name
      database_name = azurerm_mssql_database.main.name
    }
    
    synapse = {
      workspace_name = azurerm_synapse_workspace.main.name
      sql_pool       = azurerm_synapse_sql_pool.main.name
      spark_pool     = azurerm_synapse_spark_pool.main.name
      web_url        = "https://${azurerm_synapse_workspace.main.name}.dev.azuresynapse.net"
    }
    
    monitoring = {
      log_analytics     = azurerm_log_analytics_workspace.main.name
      application_insights = azurerm_application_insights.main.name
    }
  }
}