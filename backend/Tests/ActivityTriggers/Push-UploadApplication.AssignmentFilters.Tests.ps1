# Full-path tests: a queued Store app and a queued uploaded package app carry
# their assignment filter through Push-UploadApplication into Set-CIPPAssignedApplication.

BeforeAll {
    $RepoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSCommandPath))
    $script:PreviousRootPath = $env:CIPPRootPath
    $env:CIPPRootPath = $RepoRoot
    ([PSObject].Assembly.GetType('System.Management.Automation.TypeAccelerators')).GetMethod('Add').Invoke(
        $null, @('HttpStatusCode', [System.Net.HttpStatusCode]))
    class HttpResponseContext { [int]$StatusCode; [object]$Body }

    function Get-CippTable { param($tablename) @{ TableName = $tablename } }
    function Get-CIPPAzDataTableEntity {
        param($TableName, $Filter)
        if ($TableName -eq 'templates') { return $script:TemplateEntity }
        if ($TableName -eq 'apps') { return $script:QueueRow }
    }
    function Add-CIPPAzDataTableEntity {
        param($TableName, $Entity, [switch]$Force)
        if ($TableName -eq 'apps') { $script:QueueRow = [pscustomobject]$Entity }
    }
    function Remove-CIPPAzDataTableEntity {
        param($TableName, $Entity, [switch]$Force)
        if ($TableName -eq 'apps') { $script:QueueRow = $null }
    }
    function Resolve-CippBulkSelectedTenant { param($Request, $SelectedTenants) $SelectedTenants }
    function Get-Tenants { param($TenantFilter, [switch]$IncludeErrors) @([pscustomobject]@{ defaultDomainName = 'contoso.onmicrosoft.com' }) }
    function New-GraphGetRequest {
        param($uri, $tenantid, $AsApp, $ComplexFilter)
        if ($uri -like '*assignmentFilters*') { return @([pscustomobject]@{ id = 'filter-1'; displayName = 'Corp Devices' }) }
        if ($uri -like '*/assignments') { return @() }
        return @()
    }
    function New-GraphPostRequest {
        param($uri, $tenantid, $type, $body, $AddedHeaders)
        if ($uri -like '*/assign') {
            $script:AssignBody = $body | ConvertFrom-Json
            return
        }
        if ($uri -like '*/mobileApps' -and $type -eq 'POST') {
            return [pscustomobject]@{ id = 'app-created' }
        }
    }
    function Add-CIPPWinGetApp { param($AppBody, $TenantFilter) [pscustomobject]@{ Id = 'app-wg' } }
    function Add-CIPPWin32LobAppContent { [CmdletBinding()] param($AppId, $BlobPath, $ConnectionString, $EncryptedSize, $FileName, $UnencryptedSize, $EncryptionInfo, $TenantFilter, $APIName, $AppType) }
    function Get-CIPPAppPackageStorage { [pscustomobject]@{ ConnectionString = 'UseDevelopmentStorage=true' } }
    function New-CIPPAzStorageRequest {
        [CmdletBinding()]
        param($Service, $ConnectionString, $Resource, $Method, $QueryParams, $ContentType, $Body, $Headers)
        if ($Resource -like '*/metadata.json') {
            [pscustomobject]@{ Bytes = [Text.Encoding]::UTF8.GetBytes($script:PackageMetadata) }
        }
    }
    function Write-LogMessage { param($headers, $API, $tenant, $message, $sev, $Sev2, $LogData) }
    function Get-CippException { param($Exception) [pscustomobject]@{ NormalizedError = "$Exception" } }
    function ConvertTo-CIPPODataFilterValue { param($Value) $Value }

    . (Join-Path $RepoRoot 'Modules/CIPPCore/Public/Get-CippBulkStatusCode.ps1')
    . (Join-Path $RepoRoot 'Modules/CIPPCore/Public/Find-CIPPAssignmentFilter.ps1')
    . (Join-Path $RepoRoot 'Modules/CIPPCore/Public/Tools/ConvertFrom-CippAppConfig.ps1')
    . (Join-Path $RepoRoot 'Modules/CIPPCore/Public/Get-CIPPAppPackageSettingsHash.ps1')
    . (Join-Path $RepoRoot 'Modules/CIPPCore/Public/New-CIPPIntuneAppDeployment.ps1')
    . (Join-Path $RepoRoot 'Modules/CIPPCore/Public/Set-CIPPAssignedApplication.ps1')
    . (Join-Path $RepoRoot 'Modules/CIPPHTTP/Public/Entrypoints/HTTP Functions/Endpoint/Applications/Invoke-AddStoreApp.ps1')
    $DeployEndpoint = Join-Path $RepoRoot 'Modules/CIPPHTTP/Public/Entrypoints/HTTP Functions/Endpoint/Applications/Invoke-ExecDeployAppTemplate.ps1'
    . ([ScriptBlock]::Create("using namespace System.Net`n" + (Get-Content -LiteralPath $DeployEndpoint -Raw)))
    . (Join-Path $RepoRoot 'Modules/CIPPActivityTriggers/Public/Entrypoints/Activity Triggers/Applications/Push-UploadApplication.ps1')

    $script:PackageId = '6f1c2a3b-1111-2222-3333-444455556666'
    $script:PackageMetadata = (@{
            FileName = 'IntunePackage.intunewin'; SetupFile = 'setup.exe'; UnencryptedContentSize = 100; EncryptedSize = 160
            EncryptionInfo = @{ EncryptionKey = 'a2V5'; MacKey = 'bWFj'; InitializationVector = 'aXY='; Mac = 'bWFjMg=='; ProfileIdentifier = 'ProfileVersion1'; FileDigest = 'ZGln'; FileDigestAlgorithm = 'SHA256' }
        } | ConvertTo-Json -Depth 5 -Compress)
    $script:PackageTemplate = [pscustomobject]@{
        JSON = (@{ Apps = @(
                    @{ appType = 'win32PackageApp'; appName = 'Contoso Agent'; config = (@{
                                applicationName     = 'Contoso Agent'
                                packageId           = $script:PackageId
                                installCommandLine  = 'msiexec /i "agent.msi" /qn'
                                uninstallCommandLine = 'msiexec /x "{11111111-2222-3333-4444-555555555555}" /qn'
                                detectionType       = 'file'
                                detectionPath       = 'C:\Program Files\Contoso'
                                detectionFile       = 'agent.exe'
                                returnCodes         = '0=success'
                                AssignTo            = 'AllDevices'
                                AssignmentFilterName = 'Corp Devices'
                                AssignmentFilterType = 'exclude'
                            } | ConvertTo-Json -Compress) }
                ) } | ConvertTo-Json -Depth 5 -Compress)
    }
}

AfterAll {
    $env:CIPPRootPath = $script:PreviousRootPath
}

Describe 'Push-UploadApplication assignment filters' {
    BeforeEach {
        $script:QueueRow = $null
        $script:AssignBody = $null
        $script:TemplateEntity = $null
        Mock Write-LogMessage { }
        Mock Start-Sleep { }
    }

    It 'assigns a queued Store app with the filter from its queue entry' {
        $Request = [pscustomobject]@{
            Params  = @{ CIPPEndpoint = 'AddStoreApp' }
            Headers = @{}
            Body    = [pscustomobject]@{
                selectedTenants = @([pscustomobject]@{ defaultDomainName = 'contoso.onmicrosoft.com' })
                ApplicationName = 'Contoso Store'
                PackageName     = 'Contoso.Store'
                AssignTo        = 'AllDevices'
                AssignmentFilterName = 'Corp Devices'
            }
        }
        $null = Invoke-AddStoreApp -Request $Request
        $Queued = $script:QueueRow.JSON | ConvertFrom-Json
        $Queued.AssignmentFilterType | Should -Be 'include'

        Push-UploadApplication -Item @{ Name = $script:QueueRow.RowKey }

        $Target = $script:AssignBody.mobileAppAssignments.target
        $Target.'@odata.type' | Should -Be '#microsoft.graph.allDevicesAssignmentTarget'
        $Target.deviceAndAppManagementAssignmentFilterId | Should -Be 'filter-1'
        $Target.deviceAndAppManagementAssignmentFilterType | Should -Be 'include'
    }

    It 'assigns a queued package app with the template filter after Push-UploadApplication' {
        $script:TemplateEntity = $script:PackageTemplate
        $Request = [pscustomobject]@{
            Body    = [pscustomobject]@{
                templateId      = 'tpl-1'
                selectedTenants = @([pscustomobject]@{ defaultDomainName = 'contoso.onmicrosoft.com'; customerId = 'cust-1' })
                appName         = 'Contoso Agent'
            }
            Headers = @{}
            Params  = @{ CIPPEndpoint = 'ExecDeployAppTemplate' }
            Query   = @{}
        }
        $Response = Invoke-ExecDeployAppTemplate -Request $Request -TriggerMetadata $null
        $Response.StatusCode | Should -Be ([System.Net.HttpStatusCode]::OK) -Because ($Response.Body.Results -join '; ')
        $Queued = $script:QueueRow.JSON | ConvertFrom-Json
        $Queued.AssignmentFilterName | Should -Be 'Corp Devices'
        $Queued.AssignmentFilterType | Should -Be 'exclude'

        Push-UploadApplication -Item @{ Name = $script:QueueRow.RowKey }

        $Target = $script:AssignBody.mobileAppAssignments.target
        $Target.'@odata.type' | Should -Be '#microsoft.graph.allDevicesAssignmentTarget'
        $Target.deviceAndAppManagementAssignmentFilterId | Should -Be 'filter-1'
        $Target.deviceAndAppManagementAssignmentFilterType | Should -Be 'exclude'
    }
}
