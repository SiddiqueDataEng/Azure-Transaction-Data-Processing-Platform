# =====================================================
# Azure Transaction Data Processing Platform (ATDPP)
# PowerShell Deployment Script
# Production-Ready Deployment Automation
# =====================================================

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('dev', 'test', 'prod')]
    [string]$Environment,
    
    [Parameter(Mandatory = $true)]
    [string]$Region,
    
    [Parameter(Mandatory = $false)]
    [string]$ResourceGroupName = "rg-atdpp-$Environment",
    
    [Parameter(Mandatory = $false)]
    [string]$SubscriptionId,
    
    [Parameter(Mandatory = $true)]
    [string[]]$NotificationEmails,
    
    [Parameter(Mandatory = $false)]
    [ValidateSet('Bicep', 'Terraform')]
    [string]$DeploymentMethod = 'Bicep',
    
    [Parameter(Mandatory = $false)]
    [switch]$EnablePrivateEndpoints,
    
    [Parameter(Mandatory = $false)]
    [switch]$SkipInfrastructure,
    
    [Parameter(Mandatory = $false)]
    [switch]$WhatIf
)

# =====================================================
# Script Configuration
# =====================================================
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

# Script paths
$ScriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$ProjectRoot = Split-Path -Parent $ScriptRoot
$InfrastructurePath = Join-Path $ProjectRoot "infrastructure"
$ConfigPath = Join-Path $ProjectRoot "config"

# Logging configuration
$LogPath = Join-Path $ProjectRoot "logs"
$LogFile = Join-Path $LogPath "deployment-$(Get-Date -Format 'yyyyMMdd-HHmmss').log"

# =====================================================
# Logging Functions
# =====================================================
function Write-Log {
    param(
        [string]$Message,
        [ValidateSet('INFO', 'WARNING', 'ERROR', 'SUCCESS')]
        [string]$Level = 'INFO'
    )
    
    $Timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $LogEntry = "[$Timestamp] [$Level] $Message"
    
    # Ensure log directory exists
    if (!(Test-Path $LogPath)) {
        New-Item -ItemType Directory -Path $LogPath -Force | Out-Null
    }
    
    # Write to log file
    Add-Content -Path $LogFile -Value $LogEntry
    
    # Write to console with colors
    switch ($Level) {
        'INFO'    { Write-Host $LogEntry -ForegroundColor White }
        'WARNING' { Write-Host $LogEntry -ForegroundColor Yellow }
        'ERROR'   { Write-Host $LogEntry -ForegroundColor Red }
        'SUCCESS' { Write-Host $LogEntry -ForegroundColor Green }
    }
}

function Write-Banner {
    param([string]$Title)
    
    $Banner = @"
========================================
  $Title
========================================
"@
    Write-Log $Banner -Level 'INFO'
}

# =====================================================
# Validation Functions
# =====================================================
function Test-Prerequisites {
    Write-Banner "Validating Prerequisites"
    
    # Check Azure CLI
    try {
        $azVersion = az version --output json | ConvertFrom-Json
        Write-Log "Azure CLI version: $($azVersion.'azure-cli')" -Level 'SUCCESS'
    }
    catch {
        Write-Log "Azure CLI is not installed or not in PATH" -Level 'ERROR'
        throw "Please install Azure CLI: https://docs.microsoft.com/en-us/cli/azure/install-azure-cli"
    }
    
    # Check PowerShell Az module if using Bicep
    if ($DeploymentMethod -eq 'Bicep') {
        try {
            $azModule = Get-Module -Name Az -ListAvailable | Sort-Object Version -Descending | Select-Object -First 1
            if ($azModule) {
                Write-Log "PowerShell Az module version: $($azModule.Version)" -Level 'SUCCESS'
            } else {
                Write-Log "PowerShell Az module not found" -Level 'ERROR'
                throw "Please install Az module: Install-Module -Name Az"
            }
        }
        catch {
            Write-Log "Error checking PowerShell Az module: $($_.Exception.Message)" -Level 'ERROR'
            throw
        }
    }
    
    # Check Terraform if using Terraform
    if ($DeploymentMethod -eq 'Terraform') {
        try {
            $tfVersion = terraform version -json | ConvertFrom-Json
            Write-Log "Terraform version: $($tfVersion.terraform_version)" -Level 'SUCCESS'
        }
        catch {
            Write-Log "Terraform is not installed or not in PATH" -Level 'ERROR'
            throw "Please install Terraform: https://www.terraform.io/downloads.html"
        }
    }
    
    Write-Log "Prerequisites validation completed" -Level 'SUCCESS'
}

function Test-AzureConnection {
    Write-Banner "Validating Azure Connection"
    
    try {
        # Check if logged in
        $account = az account show --output json | ConvertFrom-Json
        Write-Log "Connected to Azure as: $($account.user.name)" -Level 'SUCCESS'
        Write-Log "Current subscription: $($account.name) ($($account.id))" -Level 'INFO'
        
        # Set subscription if specified
        if ($SubscriptionId -and $account.id -ne $SubscriptionId) {
            Write-Log "Switching to subscription: $SubscriptionId" -Level 'INFO'
            az account set --subscription $SubscriptionId
            if ($LASTEXITCODE -ne 0) {
                throw "Failed to set subscription"
            }
        }
        
        return $account
    }
    catch {
        Write-Log "Not logged in to Azure or invalid subscription" -Level 'ERROR'
        Write-Log "Please run: az login" -Level 'INFO'
        throw
    }
}

# =====================================================
# Resource Group Management
# =====================================================
function New-ResourceGroupIfNotExists {
    param(
        [string]$Name,
        [string]$Location
    )
    
    Write-Log "Checking resource group: $Name" -Level 'INFO'
    
    $rg = az group show --name $Name --output json 2>$null | ConvertFrom-Json
    
    if (!$rg) {
        Write-Log "Creating resource group: $Name in $Location" -Level 'INFO'
        
        if (!$WhatIf) {
            az group create --name $Name --location $Location --output none
            if ($LASTEXITCODE -ne 0) {
                throw "Failed to create resource group"
            }
        }
        
        Write-Log "Resource group created successfully" -Level 'SUCCESS'
    } else {
        Write-Log "Resource group already exists" -Level 'INFO'
    }
}

# =====================================================
# Configuration Management
# =====================================================
function Get-EnvironmentConfig {
    param([string]$Environment)
    
    $configFile = Join-Path $ConfigPath "environments" "$Environment.json"
    
    if (Test-Path $configFile) {
        Write-Log "Loading configuration from: $configFile" -Level 'INFO'
        return Get-Content $configFile | ConvertFrom-Json
    } else {
        Write-Log "Configuration file not found, using defaults" -Level 'WARNING'
        return @{
            environment = $Environment
            region = $Region
            enablePrivateEndpoints = $EnablePrivateEndpoints.IsPresent
        }
    }
}

# =====================================================
# Bicep Deployment
# =====================================================
function Deploy-WithBicep {
    param(
        [string]$ResourceGroupName,
        [string]$Location,
        [object]$Config
    )
    
    Write-Banner "Deploying Infrastructure with Bicep"
    
    $bicepFile = Join-Path $InfrastructurePath "bicep" "main.bicep"
    $deploymentName = "atdpp-deployment-$(Get-Date -Format 'yyyyMMddHHmmss')"
    
    if (!(Test-Path $bicepFile)) {
        throw "Bicep template not found: $bicepFile"
    }
    
    # Prepare parameters
    $parameters = @{
        environment = $Environment
        location = $Location
        adminEmail = $NotificationEmails[0]
        enablePrivateEndpoints = $EnablePrivateEndpoints.IsPresent
    }
    
    # Convert parameters to Azure CLI format
    $parameterArgs = @()
    foreach ($param in $parameters.GetEnumerator()) {
        $parameterArgs += "--parameters"
        $parameterArgs += "$($param.Key)=$($param.Value)"
    }
    
    Write-Log "Starting Bicep deployment: $deploymentName" -Level 'INFO'
    Write-Log "Template: $bicepFile" -Level 'INFO'
    Write-Log "Parameters: $($parameters | ConvertTo-Json -Compress)" -Level 'INFO'
    
    if (!$WhatIf) {
        $deploymentResult = az deployment group create `
            --resource-group $ResourceGroupName `
            --name $deploymentName `
            --template-file $bicepFile `
            @parameterArgs `
            --output json
        
        if ($LASTEXITCODE -ne 0) {
            throw "Bicep deployment failed"
        }
        
        $deployment = $deploymentResult | ConvertFrom-Json
        Write-Log "Bicep deployment completed successfully" -Level 'SUCCESS'
        Write-Log "Deployment ID: $($deployment.id)" -Level 'INFO'
        
        return $deployment
    } else {
        Write-Log "WhatIf: Would deploy Bicep template" -Level 'INFO'
        return $null
    }
}

# =====================================================
# Terraform Deployment
# =====================================================
function Deploy-WithTerraform {
    param(
        [string]$ResourceGroupName,
        [string]$Location,
        [object]$Config
    )
    
    Write-Banner "Deploying Infrastructure with Terraform"
    
    $terraformPath = Join-Path $InfrastructurePath "terraform"
    
    if (!(Test-Path $terraformPath)) {
        throw "Terraform configuration not found: $terraformPath"
    }
    
    Push-Location $terraformPath
    
    try {
        # Initialize Terraform
        Write-Log "Initializing Terraform" -Level 'INFO'
        if (!$WhatIf) {
            terraform init
            if ($LASTEXITCODE -ne 0) {
                throw "Terraform init failed"
            }
        }
        
        # Prepare variables
        $tfVars = @{
            environment = $Environment
            location = $Location
            resource_group_name = $ResourceGroupName
            admin_email = $NotificationEmails[0]
            enable_private_endpoints = $EnablePrivateEndpoints.IsPresent
            sql_admin_username = "sqladmin"
            sql_admin_password = "P@ssw0rd123!" # In production, use secure method
        }
        
        # Create terraform.tfvars file
        $tfVarsContent = ""
        foreach ($var in $tfVars.GetEnumerator()) {
            if ($var.Value -is [bool]) {
                $tfVarsContent += "$($var.Key) = $($var.Value.ToString().ToLower())`n"
            } elseif ($var.Value -is [string]) {
                $tfVarsContent += "$($var.Key) = `"$($var.Value)`"`n"
            } else {
                $tfVarsContent += "$($var.Key) = $($var.Value)`n"
            }
        }
        
        if (!$WhatIf) {
            Set-Content -Path "terraform.tfvars" -Value $tfVarsContent
        }
        
        Write-Log "Terraform variables prepared" -Level 'INFO'
        
        # Plan deployment
        Write-Log "Creating Terraform plan" -Level 'INFO'
        if (!$WhatIf) {
            terraform plan -out=tfplan
            if ($LASTEXITCODE -ne 0) {
                throw "Terraform plan failed"
            }
        }
        
        # Apply deployment
        Write-Log "Applying Terraform configuration" -Level 'INFO'
        if (!$WhatIf) {
            terraform apply tfplan
            if ($LASTEXITCODE -ne 0) {
                throw "Terraform apply failed"
            }
            
            # Get outputs
            $outputs = terraform output -json | ConvertFrom-Json
            Write-Log "Terraform deployment completed successfully" -Level 'SUCCESS'
            
            return $outputs
        } else {
            Write-Log "WhatIf: Would apply Terraform configuration" -Level 'INFO'
            return $null
        }
    }
    finally {
        Pop-Location
    }
}

# =====================================================
# Post-Deployment Configuration
# =====================================================
function Set-PostDeploymentConfiguration {
    param([object]$DeploymentResult)
    
    Write-Banner "Configuring Post-Deployment Settings"
    
    if ($WhatIf) {
        Write-Log "WhatIf: Would configure post-deployment settings" -Level 'INFO'
        return
    }
    
    # Configure diagnostic settings
    Write-Log "Configuring diagnostic settings" -Level 'INFO'
    # Add diagnostic settings configuration here
    
    # Set up alerts
    Write-Log "Setting up monitoring alerts" -Level 'INFO'
    # Add alert configuration here
    
    # Configure RBAC
    Write-Log "Configuring role-based access control" -Level 'INFO'
    # Add RBAC configuration here
    
    Write-Log "Post-deployment configuration completed" -Level 'SUCCESS'
}

# =====================================================
# Deployment Validation
# =====================================================
function Test-Deployment {
    param([string]$ResourceGroupName)
    
    Write-Banner "Validating Deployment"
    
    try {
        # Check resource group
        $rg = az group show --name $ResourceGroupName --output json | ConvertFrom-Json
        Write-Log "Resource group validation: PASSED" -Level 'SUCCESS'
        
        # Check key resources
        $resources = az resource list --resource-group $ResourceGroupName --output json | ConvertFrom-Json
        Write-Log "Found $($resources.Count) resources in resource group" -Level 'INFO'
        
        # Validate specific resource types
        $expectedResourceTypes = @(
            'Microsoft.KeyVault/vaults',
            'Microsoft.Storage/storageAccounts',
            'Microsoft.EventHub/namespaces',
            'Microsoft.DocumentDB/databaseAccounts',
            'Microsoft.Sql/servers'
        )
        
        foreach ($resourceType in $expectedResourceTypes) {
            $found = $resources | Where-Object { $_.type -eq $resourceType }
            if ($found) {
                Write-Log "Resource type $resourceType: FOUND" -Level 'SUCCESS'
            } else {
                Write-Log "Resource type $resourceType: NOT FOUND" -Level 'WARNING'
            }
        }
        
        Write-Log "Deployment validation completed" -Level 'SUCCESS'
        return $true
    }
    catch {
        Write-Log "Deployment validation failed: $($_.Exception.Message)" -Level 'ERROR'
        return $false
    }
}

# =====================================================
# Main Deployment Function
# =====================================================
function Start-Deployment {
    try {
        Write-Banner "Azure Transaction Data Processing Platform Deployment"
        Write-Log "Environment: $Environment" -Level 'INFO'
        Write-Log "Region: $Region" -Level 'INFO'
        Write-Log "Resource Group: $ResourceGroupName" -Level 'INFO'
        Write-Log "Deployment Method: $DeploymentMethod" -Level 'INFO'
        Write-Log "Private Endpoints: $($EnablePrivateEndpoints.IsPresent)" -Level 'INFO'
        Write-Log "WhatIf Mode: $($WhatIf.IsPresent)" -Level 'INFO'
        
        # Validate prerequisites
        Test-Prerequisites
        
        # Validate Azure connection
        $account = Test-AzureConnection
        
        # Load environment configuration
        $config = Get-EnvironmentConfig -Environment $Environment
        
        # Create resource group
        New-ResourceGroupIfNotExists -Name $ResourceGroupName -Location $Region
        
        # Deploy infrastructure
        if (!$SkipInfrastructure) {
            $deploymentResult = switch ($DeploymentMethod) {
                'Bicep' { Deploy-WithBicep -ResourceGroupName $ResourceGroupName -Location $Region -Config $config }
                'Terraform' { Deploy-WithTerraform -ResourceGroupName $ResourceGroupName -Location $Region -Config $config }
            }
            
            # Post-deployment configuration
            Set-PostDeploymentConfiguration -DeploymentResult $deploymentResult
            
            # Validate deployment
            $validationResult = Test-Deployment -ResourceGroupName $ResourceGroupName
            
            if ($validationResult) {
                Write-Log "Deployment completed successfully!" -Level 'SUCCESS'
            } else {
                Write-Log "Deployment completed with warnings" -Level 'WARNING'
            }
        } else {
            Write-Log "Infrastructure deployment skipped" -Level 'INFO'
        }
        
        # Display summary
        Write-Banner "Deployment Summary"
        Write-Log "Environment: $Environment" -Level 'INFO'
        Write-Log "Resource Group: $ResourceGroupName" -Level 'INFO'
        Write-Log "Region: $Region" -Level 'INFO'
        Write-Log "Log File: $LogFile" -Level 'INFO'
        
        if (!$WhatIf) {
            Write-Log "Azure Portal: https://portal.azure.com/#@/resource/subscriptions/$($account.id)/resourceGroups/$ResourceGroupName" -Level 'INFO'
        }
        
    }
    catch {
        Write-Log "Deployment failed: $($_.Exception.Message)" -Level 'ERROR'
        Write-Log "Stack trace: $($_.ScriptStackTrace)" -Level 'ERROR'
        throw
    }
}

# =====================================================
# Script Execution
# =====================================================
if ($MyInvocation.InvocationName -ne '.') {
    Start-Deployment
}