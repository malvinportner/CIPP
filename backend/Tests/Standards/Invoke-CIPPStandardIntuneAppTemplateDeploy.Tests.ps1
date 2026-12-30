# Pester test for the assignment filter carried from an app template into the standard's deployment call.

BeforeAll {
    $RepoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSCommandPath))

    function Test-CIPPStandardLicense { [CmdletBinding()] param($StandardName, $StandardFilter, $TenantFilter, $Preset) $true }
    function New-GraphGetRequest { [CmdletBinding()] param($Uri, $tenantid, $AsApp, $ComplexFilter) @() }
    function Get-CIPPTable { [CmdletBinding()] param($TableName) @{ TableName = $TableName } }
    function Get-CIPPAzDataTableEntity { [CmdletBinding()] param($TableName, $Filter) }
    function New-CIPPIntuneAppDeployment { [CmdletBinding()] param($AppConfig, $TenantFilter, $APIName) }
    function Write-LogMessage { [CmdletBinding()] param($headers, $API, $tenant, $message, $sev, $LogData) }
    function Write-StandardsAlert { [CmdletBinding()] param($message, $object, $tenant, $standardName, $standardId) }
    function Set-CIPPStandardsCompareField { [CmdletBinding()] param($FieldName, $FieldValue, $CurrentValue, $ExpectedValue, $TenantFilter, [bool]$LicenseAvailable = $true, [array]$BulkFields) }
    function Get-CippException { [CmdletBinding()] param($Exception) [pscustomobject]@{ NormalizedError = "$Exception" } }

    . (Join-Path $RepoRoot 'Modules/CIPPCore/Public/Tools/ConvertFrom-CippAppConfig.ps1')
    . (Join-Path $RepoRoot 'Modules/CIPPStandards/Public/Standards/Invoke-CIPPStandardIntuneAppTemplateDeploy.ps1')

    $script:Tenant = 'contoso.onmicrosoft.com'
    $script:Template = [pscustomobject]@{
        JSON = (@{ Displayname = 'Apps'; Apps = @(
                    @{ appType = 'StoreApp'; appName = 'Contoso Store'; config = (@{
                                ApplicationName      = 'Contoso Store'
                                ResolvedPackageName  = 'Contoso.Store'
                                AssignTo             = 'AllDevices'
                                AssignmentFilterName = 'Corp Devices'
                                AssignmentFilterType = 'exclude'
                            } | ConvertTo-Json -Compress) }
                ) } | ConvertTo-Json -Depth 10 -Compress)
    }
}

Describe 'Invoke-CIPPStandardIntuneAppTemplateDeploy assignment filter' {
    BeforeEach {
        Mock Get-CIPPAzDataTableEntity { $script:Template }
        Mock New-CIPPIntuneAppDeployment { }
        Mock Write-LogMessage { }
    }

    It 'copies the template filter pair into the app deployment config' {
        $Settings = [pscustomobject]@{
            templateIds = @('tpl-1')
            remediate   = $true
            report      = $false
            alert       = $false
        }

        Invoke-CIPPStandardIntuneAppTemplateDeploy -Tenant $script:Tenant -Settings $Settings

        Should -Invoke New-CIPPIntuneAppDeployment -Times 1 -Exactly -ParameterFilter {
            $TenantFilter -eq $script:Tenant -and
            $AppConfig.AssignmentFilterName -eq 'Corp Devices' -and
            $AppConfig.AssignmentFilterType -eq 'exclude'
        }
    }
}
