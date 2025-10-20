# =====================================================
# Azure Transaction Data Processing Platform (ATDPP)
# Terraform Variables
# =====================================================

variable "environment" {
  description = "Environment name (dev, test, prod)"
  type        = string
  default     = "dev"
  
  validation {
    condition     = contains(["dev", "test", "prod"], var.environment)
    error_message = "Environment must be one of: dev, test, prod."
  }
}

variable "location" {
  description = "Azure region for deployment"
  type        = string
  default     = "East US"
}

variable "resource_group_name" {
  description = "Name of the resource group"
  type        = string
}

variable "admin_email" {
  description = "Administrator email for notifications"
  type        = string
}

variable "enable_private_endpoints" {
  description = "Enable private endpoints for production security"
  type        = bool
  default     = false
}

variable "sql_admin_username" {
  description = "SQL Server administrator username"
  type        = string
  default     = "sqladmin"
  sensitive   = true
}

variable "sql_admin_password" {
  description = "SQL Server administrator password"
  type        = string
  sensitive   = true
}

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default = {
    Owner       = "DataEngineering"
    CostCenter  = "IT-DataPlatform"
    Project     = "ATDPP"
  }
}

# =====================================================
# Event Hub Configuration
# =====================================================
variable "eventhub_sku" {
  description = "Event Hub namespace SKU"
  type        = string
  default     = "Standard"
  
  validation {
    condition     = contains(["Basic", "Standard", "Premium"], var.eventhub_sku)
    error_message = "Event Hub SKU must be Basic, Standard, or Premium."
  }
}

variable "eventhub_capacity" {
  description = "Event Hub namespace capacity (throughput units)"
  type        = number
  default     = 2
  
  validation {
    condition     = var.eventhub_capacity >= 1 && var.eventhub_capacity <= 20
    error_message = "Event Hub capacity must be between 1 and 20."
  }
}

# =====================================================
# Cosmos DB Configuration
# =====================================================
variable "cosmosdb_consistency_level" {
  description = "Cosmos DB consistency level"
  type        = string
  default     = "Session"
  
  validation {
    condition = contains([
      "Eventual", "Session", "BoundedStaleness", "Strong", "ConsistentPrefix"
    ], var.cosmosdb_consistency_level)
    error_message = "Invalid Cosmos DB consistency level."
  }
}

variable "cosmosdb_throughput" {
  description = "Cosmos DB database throughput (RU/s)"
  type        = number
  default     = 1000
  
  validation {
    condition     = var.cosmosdb_throughput >= 400
    error_message = "Cosmos DB throughput must be at least 400 RU/s."
  }
}

# =====================================================
# SQL Database Configuration
# =====================================================
variable "sql_database_sku" {
  description = "SQL Database SKU"
  type        = string
  default     = "S1"
}

variable "sql_database_max_size_gb" {
  description = "SQL Database maximum size in GB"
  type        = number
  default     = 30
}

# =====================================================
# Synapse Configuration
# =====================================================
variable "synapse_sql_pool_sku" {
  description = "Synapse SQL Pool SKU"
  type        = string
  default     = "DW100c"
}

variable "synapse_spark_node_size" {
  description = "Synapse Spark Pool node size"
  type        = string
  default     = "Medium"
  
  validation {
    condition     = contains(["Small", "Medium", "Large", "XLarge", "XXLarge"], var.synapse_spark_node_size)
    error_message = "Invalid Synapse Spark node size."
  }
}

variable "synapse_spark_node_count" {
  description = "Synapse Spark Pool node count"
  type        = number
  default     = 3
  
  validation {
    condition     = var.synapse_spark_node_count >= 3
    error_message = "Synapse Spark node count must be at least 3."
  }
}

# =====================================================
# Stream Analytics Configuration
# =====================================================
variable "stream_analytics_streaming_units" {
  description = "Stream Analytics job streaming units"
  type        = number
  default     = 3
  
  validation {
    condition     = var.stream_analytics_streaming_units >= 1
    error_message = "Stream Analytics streaming units must be at least 1."
  }
}

# =====================================================
# Monitoring Configuration
# =====================================================
variable "log_analytics_retention_days" {
  description = "Log Analytics workspace retention in days"
  type        = number
  default     = 30
  
  validation {
    condition     = var.log_analytics_retention_days >= 30 && var.log_analytics_retention_days <= 730
    error_message = "Log Analytics retention must be between 30 and 730 days."
  }
}

variable "log_analytics_daily_quota_gb" {
  description = "Log Analytics workspace daily quota in GB"
  type        = number
  default     = 1
}

# =====================================================
# Security Configuration
# =====================================================
variable "key_vault_soft_delete_retention_days" {
  description = "Key Vault soft delete retention in days"
  type        = number
  default     = 90
  
  validation {
    condition     = var.key_vault_soft_delete_retention_days >= 7 && var.key_vault_soft_delete_retention_days <= 90
    error_message = "Key Vault soft delete retention must be between 7 and 90 days."
  }
}

variable "storage_account_replication_type" {
  description = "Storage account replication type"
  type        = string
  default     = "LRS"
  
  validation {
    condition     = contains(["LRS", "GRS", "RAGRS", "ZRS", "GZRS", "RAGZRS"], var.storage_account_replication_type)
    error_message = "Invalid storage account replication type."
  }
}

# =====================================================
# Network Configuration
# =====================================================
variable "allowed_ip_ranges" {
  description = "List of allowed IP ranges for firewall rules"
  type        = list(string)
  default     = []
}

variable "virtual_network_enabled" {
  description = "Enable virtual network integration"
  type        = bool
  default     = false
}

# =====================================================
# Backup and Disaster Recovery
# =====================================================
variable "backup_retention_days" {
  description = "Backup retention period in days"
  type        = number
  default     = 7
  
  validation {
    condition     = var.backup_retention_days >= 1 && var.backup_retention_days <= 35
    error_message = "Backup retention must be between 1 and 35 days."
  }
}

variable "geo_redundant_backup_enabled" {
  description = "Enable geo-redundant backup"
  type        = bool
  default     = false
}

# =====================================================
# Cost Management
# =====================================================
variable "auto_pause_enabled" {
  description = "Enable auto-pause for compute resources"
  type        = bool
  default     = true
}

variable "auto_pause_delay_minutes" {
  description = "Auto-pause delay in minutes"
  type        = number
  default     = 15
  
  validation {
    condition     = var.auto_pause_delay_minutes >= 5
    error_message = "Auto-pause delay must be at least 5 minutes."
  }
}

# =====================================================
# Feature Flags
# =====================================================
variable "enable_advanced_threat_protection" {
  description = "Enable Advanced Threat Protection"
  type        = bool
  default     = false
}

variable "enable_diagnostic_settings" {
  description = "Enable diagnostic settings for all resources"
  type        = bool
  default     = true
}

variable "enable_azure_defender" {
  description = "Enable Azure Defender for security"
  type        = bool
  default     = false
}