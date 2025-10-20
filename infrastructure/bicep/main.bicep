// =====================================================
// Azure Transaction Data Processing Platform (ATDPP)
// Main Bicep Template - Production-Ready Infrastructure
// =====================================================

@description('Environment name (dev, test, prod)')
@allowed(['dev', 'test', 'prod'])
param environment string = 'dev'

@description('Azure region for deployment')
param location string = resourceGroup().location

@description('Unique suffix for resource names')
param uniqueSuffix string = substring(uniqueString(resourceGroup().id), 0, 6)

@description('Administrator email for notifications')
param adminEmail string

@description('Enable private endpoints for production')
param enablePrivateEndpoints bool = false

@description('Tags to apply to all resources')
param tags object = {
  Environment: environment
  Project: 'ATDPP'
  Owner: 'DataEngineering'
  CostCenter: 'IT-DataPlatform'
}

// =====================================================
// Variables
// =====================================================
var resourcePrefix = 'atdpp-${environment}-${uniqueSuffix}'
var keyVaultName = 'kv-${resourcePrefix}'
var storageAccountName = 'st${replace(resourcePrefix, '-', '')}'
var eventHubNamespace = 'eh-${resourcePrefix}'
var streamAnalyticsJob = 'asa-${resourcePrefix}'
var cosmosDbAccount = 'cosmos-${resourcePrefix}'
var sqlServerName = 'sql-${resourcePrefix}'
var synapseWorkspace = 'synapse-${resourcePrefix}'
var dataFactoryName = 'adf-${resourcePrefix}'
var mlWorkspaceName = 'ml-${resourcePrefix}'
var logAnalyticsWorkspace = 'log-${resourcePrefix}'
var appInsightsName = 'ai-${resourcePrefix}'

// =====================================================
// Key Vault
// =====================================================
resource keyVault 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: keyVaultName
  location: location
  tags: tags
  properties: {
    sku: {
      family: 'A'
      name: 'standard'
    }
    tenantId: subscription().tenantId
    enabledForDeployment: true
    enabledForTemplateDeployment: true
    enabledForDiskEncryption: true
    enableRbacAuthorization: true
    enableSoftDelete: true
    softDeleteRetentionInDays: 90
    enablePurgeProtection: true
    networkAcls: {
      defaultAction: enablePrivateEndpoints ? 'Deny' : 'Allow'
      bypass: 'AzureServices'
    }
  }
}

// =====================================================
// Storage Account
// =====================================================
resource storageAccount 'Microsoft.Storage/storageAccounts@2023-01-01' = {
  name: storageAccountName
  location: location
  tags: tags
  sku: {
    name: environment == 'prod' ? 'Standard_ZRS' : 'Standard_LRS'
  }
  kind: 'StorageV2'
  properties: {
    accessTier: 'Hot'
    supportsHttpsTrafficOnly: true
    minimumTlsVersion: 'TLS1_2'
    allowBlobPublicAccess: false
    allowSharedKeyAccess: true
    networkAcls: {
      defaultAction: enablePrivateEndpoints ? 'Deny' : 'Allow'
      bypass: 'AzureServices'
    }
    encryption: {
      services: {
        blob: {
          enabled: true
        }
        file: {
          enabled: true
        }
      }
      keySource: 'Microsoft.Storage'
    }
  }
}

// Storage containers
resource blobServices 'Microsoft.Storage/storageAccounts/blobServices@2023-01-01' = {
  parent: storageAccount
  name: 'default'
}

resource containers 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-01-01' = [for containerName in [
  'raw-transactions'
  'processed-transactions'
  'fraud-alerts'
  'ml-models'
  'reports'
  'archive'
]: {
  parent: blobServices
  name: containerName
  properties: {
    publicAccess: 'None'
  }
}]

// =====================================================
// Event Hub Namespace
// =====================================================
resource eventHubNamespaceResource 'Microsoft.EventHub/namespaces@2023-01-01-preview' = {
  name: eventHubNamespace
  location: location
  tags: tags
  sku: {
    name: environment == 'prod' ? 'Standard' : 'Basic'
    tier: environment == 'prod' ? 'Standard' : 'Basic'
    capacity: environment == 'prod' ? 10 : 2
  }
  properties: {
    minimumTlsVersion: '1.2'
    publicNetworkAccess: enablePrivateEndpoints ? 'Disabled' : 'Enabled'
    disableLocalAuth: false
    zoneRedundant: environment == 'prod'
    isAutoInflateEnabled: environment == 'prod'
    maximumThroughputUnits: environment == 'prod' ? 20 : 2
  }
}

// Event Hubs
resource eventHubs 'Microsoft.EventHub/namespaces/eventhubs@2023-01-01-preview' = [for hubConfig in [
  { name: 'transactions', partitions: 8, retention: 7 }
  { name: 'fraud-alerts', partitions: 4, retention: 3 }
  { name: 'customer-events', partitions: 4, retention: 1 }
]: {
  parent: eventHubNamespaceResource
  name: hubConfig.name
  properties: {
    messageRetentionInDays: hubConfig.retention
    partitionCount: hubConfig.partitions
    status: 'Active'
  }
}]

// =====================================================
// Cosmos DB
// =====================================================
resource cosmosDbAccount 'Microsoft.DocumentDB/databaseAccounts@2023-11-15' = {
  name: cosmosDbAccount
  location: location
  tags: tags
  kind: 'GlobalDocumentDB'
  properties: {
    consistencyPolicy: {
      defaultConsistencyLevel: 'Session'
    }
    locations: [
      {
        locationName: location
        failoverPriority: 0
        isZoneRedundant: environment == 'prod'
      }
    ]
    databaseAccountOfferType: 'Standard'
    enableAutomaticFailover: environment == 'prod'
    enableMultipleWriteLocations: false
    publicNetworkAccess: enablePrivateEndpoints ? 'Disabled' : 'Enabled'
    networkAclBypass: 'AzureServices'
    backupPolicy: {
      type: 'Periodic'
      periodicModeProperties: {
        backupIntervalInMinutes: environment == 'prod' ? 240 : 1440
        backupRetentionIntervalInHours: environment == 'prod' ? 720 : 168
        backupStorageRedundancy: environment == 'prod' ? 'Geo' : 'Local'
      }
    }
  }
}

// Cosmos DB Database
resource cosmosDatabase 'Microsoft.DocumentDB/databaseAccounts/sqlDatabases@2023-11-15' = {
  parent: cosmosDbAccount
  name: 'TransactionDB'
  properties: {
    resource: {
      id: 'TransactionDB'
    }
    options: {
      throughput: environment == 'prod' ? 4000 : 1000
    }
  }
}

// Cosmos DB Containers
resource cosmosContainers 'Microsoft.DocumentDB/databaseAccounts/sqlDatabases/containers@2023-11-15' = [for containerConfig in [
  { name: 'transactions', partitionKey: '/customer_id', throughput: 2000 }
  { name: 'fraud-scores', partitionKey: '/transaction_id', throughput: 1000 }
  { name: 'customer-profiles', partitionKey: '/customer_id', throughput: 1000 }
]: {
  parent: cosmosDatabase
  name: containerConfig.name
  properties: {
    resource: {
      id: containerConfig.name
      partitionKey: {
        paths: [containerConfig.partitionKey]
        kind: 'Hash'
      }
      indexingPolicy: {
        indexingMode: 'consistent'
        automatic: true
        includedPaths: [
          {
            path: '/*'
          }
        ]
      }
    }
    options: {
      throughput: containerConfig.throughput
    }
  }
}]

// =====================================================
// SQL Server and Database
// =====================================================
resource sqlServer 'Microsoft.Sql/servers@2023-05-01-preview' = {
  name: sqlServerName
  location: location
  tags: tags
  properties: {
    administratorLogin: 'sqladmin'
    administratorLoginPassword: 'P@ssw0rd123!' // In production, use Key Vault reference
    version: '12.0'
    minimalTlsVersion: '1.2'
    publicNetworkAccess: enablePrivateEndpoints ? 'Disabled' : 'Enabled'
  }
}

resource sqlDatabase 'Microsoft.Sql/servers/databases@2023-05-01-preview' = {
  parent: sqlServer
  name: 'TransactionDB'
  location: location
  tags: tags
  sku: {
    name: environment == 'prod' ? 'S2' : 'S1'
    tier: 'Standard'
  }
  properties: {
    collation: 'SQL_Latin1_General_CP1_CI_AS'
    maxSizeBytes: environment == 'prod' ? 268435456000 : 32212254720 // 250GB prod, 30GB dev
    catalogCollation: 'SQL_Latin1_General_CP1_CI_AS'
    zoneRedundant: environment == 'prod'
    readScale: environment == 'prod' ? 'Enabled' : 'Disabled'
  }
}

// SQL Server Firewall Rules
resource sqlFirewallRules 'Microsoft.Sql/servers/firewallRules@2023-05-01-preview' = {
  parent: sqlServer
  name: 'AllowAzureServices'
  properties: {
    startIpAddress: '0.0.0.0'
    endIpAddress: '0.0.0.0'
  }
}

// =====================================================
// Log Analytics Workspace
// =====================================================
resource logAnalytics 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: logAnalyticsWorkspace
  location: location
  tags: tags
  properties: {
    sku: {
      name: 'PerGB2018'
    }
    retentionInDays: environment == 'prod' ? 90 : 30
    features: {
      enableLogAccessUsingOnlyResourcePermissions: true
    }
    workspaceCapping: {
      dailyQuotaGb: environment == 'prod' ? 10 : 1
    }
    publicNetworkAccessForIngestion: 'Enabled'
    publicNetworkAccessForQuery: 'Enabled'
  }
}

// =====================================================
// Application Insights
// =====================================================
resource appInsights 'Microsoft.Insights/components@2020-02-02' = {
  name: appInsightsName
  location: location
  tags: tags
  kind: 'web'
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: logAnalytics.id
    IngestionMode: 'LogAnalytics'
    publicNetworkAccessForIngestion: 'Enabled'
    publicNetworkAccessForQuery: 'Enabled'
  }
}

// =====================================================
// Stream Analytics Job
// =====================================================
resource streamAnalytics 'Microsoft.StreamAnalytics/streamingjobs@2021-10-01-preview' = {
  name: streamAnalyticsJob
  location: location
  tags: tags
  properties: {
    sku: {
      name: 'Standard'
    }
    outputErrorPolicy: 'Stop'
    eventsOutOfOrderPolicy: 'Adjust'
    eventsOutOfOrderMaxDelayInSeconds: 0
    eventsLateArrivalMaxDelayInSeconds: 5
    dataLocale: 'en-US'
    compatibilityLevel: '1.2'
    contentStoragePolicy: 'SystemAccount'
    jobType: 'Cloud'
  }
}

// =====================================================
// Data Factory
// =====================================================
resource dataFactory 'Microsoft.DataFactory/factories@2018-06-01' = {
  name: dataFactoryName
  location: location
  tags: tags
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    publicNetworkAccess: enablePrivateEndpoints ? 'Disabled' : 'Enabled'
    globalParameters: {
      environment: {
        type: 'string'
        value: environment
      }
    }
  }
}

// =====================================================
// Synapse Analytics Workspace
// =====================================================
resource synapseWorkspaceResource 'Microsoft.Synapse/workspaces@2021-06-01' = {
  name: synapseWorkspace
  location: location
  tags: tags
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    defaultDataLakeStorage: {
      accountUrl: storageAccount.properties.primaryEndpoints.dfs
      filesystem: 'synapse'
    }
    sqlAdministratorLogin: 'sqladmin'
    sqlAdministratorLoginPassword: 'P@ssw0rd123!' // In production, use Key Vault reference
    managedVirtualNetwork: 'default'
    publicNetworkAccess: enablePrivateEndpoints ? 'Disabled' : 'Enabled'
    managedResourceGroupName: 'rg-${synapseWorkspace}-managed'
  }
}

// Synapse SQL Pool
resource synapseSqlPool 'Microsoft.Synapse/workspaces/sqlPools@2021-06-01' = {
  parent: synapseWorkspaceResource
  name: 'TransactionDW'
  location: location
  tags: tags
  sku: {
    name: environment == 'prod' ? 'DW200c' : 'DW100c'
  }
  properties: {
    createMode: 'Default'
    collation: 'SQL_Latin1_General_CP1_CI_AS'
  }
}

// Synapse Spark Pool
resource synapseSparkPool 'Microsoft.Synapse/workspaces/bigDataPools@2021-06-01' = {
  parent: synapseWorkspaceResource
  name: 'TransactionSpark'
  location: location
  tags: tags
  properties: {
    nodeCount: environment == 'prod' ? 5 : 3
    nodeSizeFamily: 'MemoryOptimized'
    nodeSize: environment == 'prod' ? 'Large' : 'Medium'
    autoScale: {
      enabled: true
      minNodeCount: environment == 'prod' ? 3 : 3
      maxNodeCount: environment == 'prod' ? 10 : 5
    }
    autoPause: {
      enabled: true
      delayInMinutes: 15
    }
    sparkVersion: '3.4'
    libraryRequirements: {
      content: 'numpy\npandas\nscikit-learn\nmlflow'
      filename: 'requirements.txt'
    }
  }
}

// =====================================================
// Machine Learning Workspace
// =====================================================
resource mlWorkspace 'Microsoft.MachineLearningServices/workspaces@2023-10-01' = {
  name: mlWorkspaceName
  location: location
  tags: tags
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    friendlyName: 'Transaction ML Workspace'
    storageAccount: storageAccount.id
    keyVault: keyVault.id
    applicationInsights: appInsights.id
    publicNetworkAccess: enablePrivateEndpoints ? 'Disabled' : 'Enabled'
    hbiWorkspace: environment == 'prod'
  }
}

// =====================================================
// Outputs
// =====================================================
output resourceGroupName string = resourceGroup().name
output keyVaultName string = keyVault.name
output storageAccountName string = storageAccount.name
output eventHubNamespace string = eventHubNamespaceResource.name
output cosmosDbAccount string = cosmosDbAccount.name
output sqlServerName string = sqlServer.name
output synapseWorkspaceName string = synapseWorkspaceResource.name
output dataFactoryName string = dataFactory.name
output mlWorkspaceName string = mlWorkspace.name
output logAnalyticsWorkspaceName string = logAnalytics.name
output appInsightsName string = appInsights.name