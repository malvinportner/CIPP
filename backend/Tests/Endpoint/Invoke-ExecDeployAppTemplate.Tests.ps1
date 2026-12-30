# Pester tests for Invoke-ExecDeployAppTemplate: deploying one application of a template, as the Applications
# page does for packages, and the assignment override it sends.

BeforeAll {
    $RepoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSCommandPath))

    class HttpResponseContext {
        [int]$StatusCode
        [object]$Body
        [object]$ContentType
    }

    function Get-CippTable { param($tablename) @{ TableName = $tablename } }
    function Get-CIPPAzDataTableEntity { param($Filter) }
    function Add-CIPPAzDataTableEntity { param($Entity, $TableName, $Force) }
    function ConvertTo-CIPPODataFilterValue { param($Value) $Value }
    function Resolve-CippBulkSelectedTenant { param($Request, $SelectedTenants) $SelectedTenants }
    function Write-LogMessage { param($headers, $API, $tenant, $message, $Sev, $LogData) }
    function Get-CippException { param($Exception) @{ NormalizedError = "$Exception" } }
    . (Join-Path $RepoRoot 'Modules/CIPPCore/Public/Tools/ConvertFrom-CippAppConfig.ps1')
    . (Join-Path $RepoRoot 'Modules/CIPPCore/Public/Get-CippBulkStatusCode.ps1')
    . (Join-Path $RepoRoot 'Modules/CIPPHTTP/Public/Entrypoints/HTTP Functions/Endpoint/Applications/Invoke-AddStoreApp.ps1')
    function Invoke-AddEdgeApp {
        param($Request, $TriggerMetadata)
        [PSCustomObject]@{ StatusCode = [System.Net.HttpStatusCode]::MultiStatus; Body = @{ Results = @('Failed to deploy Edge for tenant B') } }
    }

    $EndpointPath = Join-Path $RepoRoot 'Modules/CIPPHTTP/Public/Entrypoints/HTTP Functions/Endpoint/Applications/Invoke-ExecDeployAppTemplate.ps1'
    . ([ScriptBlock]::Create("using namespace System.Net`n" + (Get-Content -LiteralPath $EndpointPath -Raw)))

    $script:Template = [pscustomobject]@{
        JSON = (@{ Apps = @(
                    @{ appType = 'win32PackageApp'; appName = 'Contoso Agent'; config = (@{ applicationName = 'Contoso Agent'; packageId = 'p1'; AssignTo = 'AllDevices' } | ConvertTo-Json -Compress) }
                    @{ appType = 'macOSPackageApp'; appName = 'Contoso for Mac'; config = (@{ applicationName = 'Contoso for Mac'; packageId = 'p2' } | ConvertTo-Json -Compress) }
                ) } | ConvertTo-Json -Depth 5 -Compress)
    }
    $script:FilterTemplate = [pscustomobject]@{
        JSON = (@{ Apps = @(
                    @{ appType = 'win32PackageApp'; appName = 'Contoso Filtered'; config = (@{ applicationName = 'Contoso Filtered'; packageId = 'p3'; AssignTo = 'AllDevices'; AssignmentFilterName = 'Corp Devices'; AssignmentFilterType = 'exclude' } | ConvertTo-Json -Compress) }
                    @{ appType = 'StoreApp'; appName = 'Contoso Store'; config = (@{ ApplicationName = 'Contoso Store'; packagename = 'Contoso.Store'; AssignTo = 'AllDevices'; AssignmentFilterName = 'Old Filter'; AssignmentFilterType = 'exclude' } | ConvertTo-Json -Compress) }
                ) } | ConvertTo-Json -Depth 5 -Compress)
    }
    $script:PartialTemplate = [pscustomobject]@{
        JSON = (@{ Apps = @(
                    @{ appType = 'edgeApp'; appName = 'Contoso Edge'; config = (@{ AssignTo = 'AllDevices' } | ConvertTo-Json -Compress) }
                ) } | ConvertTo-Json -Depth 5 -Compress)
    }
    function New-DeployRequest {
        param([hashtable]$Body)
        [pscustomobject]@{ Body = [pscustomobject](@{ templateId = 't1'; selectedTenants = @([pscustomobject]@{ defaultDomainName = 'contoso.onmicrosoft.com'; customerId = 'c1' }) } + $Body); Headers = @{}; Params = @{ CIPPEndpoint = 'ExecDeployAppTemplate' }; Query = @{} }
    }
}

Describe 'Invoke-ExecDeployAppTemplate' {
    BeforeEach {
        $script:Queued = [System.Collections.Generic.List[object]]::new()
        Mock Get-CIPPAzDataTableEntity { $script:Template }
        Mock Add-CIPPAzDataTableEntity { $script:Queued.Add(($Entity.JSON | ConvertFrom-Json)) }
    }

    It 'queues every application of the template without appName' {
        $Response = Invoke-ExecDeployAppTemplate -Request (New-DeployRequest @{}) -TriggerMetadata $null

        $Response.StatusCode | Should -Be ([HttpStatusCode]::OK)
        $script:Queued.Applicationname | Should -Be @('Contoso Agent', 'Contoso for Mac')
    }

    It 'queues only the named application' {
        $Response = Invoke-ExecDeployAppTemplate -Request (New-DeployRequest @{ appName = 'Contoso for Mac' }) -TriggerMetadata $null

        $Response.StatusCode | Should -Be ([HttpStatusCode]::OK)
        $script:Queued.Count | Should -Be 1
        $script:Queued[0].type | Should -Be 'MacOSPackageApp'
        $script:Queued[0].tenant | Should -Be 'contoso.onmicrosoft.com'
    }

    It 'refuses an application that is not in the template' {
        $Response = Invoke-ExecDeployAppTemplate -Request (New-DeployRequest @{ appName = 'Fabrikam' }) -TriggerMetadata $null

        $Response.StatusCode | Should -Be ([HttpStatusCode]::NotFound)
        $script:Queued.Count | Should -Be 0
    }

    It 'applies picked groups and exclusions sent with an assignment override' {
        $null = Invoke-ExecDeployAppTemplate -Request (New-DeployRequest @{ appName = 'Contoso Agent'; AssignTo = 'customGroup'; customGroup = 'Pilot'; GroupIds = @('g1'); excludeGroup = 'Kiosks'; ExcludeGroupIds = @('g2') }) -TriggerMetadata $null

        $script:Queued[0].assignTo | Should -Be 'Pilot'
        $script:Queued[0].GroupIds | Should -Be @('g1')
        $script:Queued[0].excludeGroup | Should -Be 'Kiosks'
        $script:Queued[0].ExcludeGroupIds | Should -Be @('g2')
    }

    It 'keeps the template assignment without an override' {
        $null = Invoke-ExecDeployAppTemplate -Request (New-DeployRequest @{ appName = 'Contoso Agent' }) -TriggerMetadata $null

        $script:Queued[0].assignTo | Should -Be 'AllDevices'
    }

    It 'returns 207 and logs a warning when a child handler reports a partial result' {
        Mock Get-CIPPAzDataTableEntity { $script:PartialTemplate }
        Mock Write-LogMessage { }

        $Response = Invoke-ExecDeployAppTemplate -Request (New-DeployRequest @{ appName = 'Contoso Edge' }) -TriggerMetadata $null

        $Response.StatusCode | Should -Be ([HttpStatusCode]::MultiStatus)
        $Response.Body.Results | Should -Contain 'Failed to deploy Edge for tenant B'
        Should -Invoke Write-LogMessage -Times 1 -Exactly -ParameterFilter {
            $Sev -eq 'Warning' -and $tenant -eq 'Global' -and $message -like "*Partially deployed app 'Contoso Edge'*"
        }
    }

    Context 'assignment filter overrides' {
        BeforeEach {
            Mock Get-CIPPAzDataTableEntity { $script:FilterTemplate }
        }

        It 'preserves the template filter when no override is supplied' {
            $null = Invoke-ExecDeployAppTemplate -Request (New-DeployRequest @{ appName = 'Contoso Filtered' }) -TriggerMetadata $null

            $script:Queued[0].AssignmentFilterName | Should -Be 'Corp Devices'
            $script:Queued[0].AssignmentFilterType | Should -Be 'exclude'
        }

        It 'replaces both filter keys when a name override is supplied without a type' {
            $null = Invoke-ExecDeployAppTemplate -Request (New-DeployRequest @{ appName = 'Contoso Filtered'; AssignmentFilterName = ' New Filter ' }) -TriggerMetadata $null

            $script:Queued[0].AssignmentFilterName | Should -Be 'New Filter'
            $script:Queued[0].AssignmentFilterType | Should -Be 'include'
        }

        It 'uses the override exclude type' {
            $null = Invoke-ExecDeployAppTemplate -Request (New-DeployRequest @{ appName = 'Contoso Filtered'; AssignmentFilterName = 'New Filter'; AssignmentFilterType = 'exclude' }) -TriggerMetadata $null

            $script:Queued[0].AssignmentFilterName | Should -Be 'New Filter'
            $script:Queued[0].AssignmentFilterType | Should -Be 'exclude'
        }

        It 'ignores a type-only override and keeps the template filter' {
            $null = Invoke-ExecDeployAppTemplate -Request (New-DeployRequest @{ appName = 'Contoso Filtered'; AssignmentFilterName = '   '; AssignmentFilterType = 'include' }) -TriggerMetadata $null

            $script:Queued[0].AssignmentFilterName | Should -Be 'Corp Devices'
            $script:Queued[0].AssignmentFilterType | Should -Be 'exclude'
        }

        It 'applies a filter override while keeping the template assignment' {
            $null = Invoke-ExecDeployAppTemplate -Request (New-DeployRequest @{ appName = 'Contoso Filtered'; AssignmentFilterName = 'New Filter'; AssignmentFilterType = 'exclude' }) -TriggerMetadata $null

            $script:Queued[0].assignTo | Should -Be 'AllDevices'
            $script:Queued[0].AssignmentFilterName | Should -Be 'New Filter'
        }

        It 'merges the filter override into the Store app handler request' {
            $Response = Invoke-ExecDeployAppTemplate -Request (New-DeployRequest @{ appName = 'Contoso Store'; AssignmentFilterName = 'New Filter' }) -TriggerMetadata $null

            $Response.StatusCode | Should -Be ([HttpStatusCode]::OK)
            $Response.Body.Results | Should -BeLike '*Successfully added Store App*'
            $script:Queued[0].ApplicationName | Should -Be 'Contoso Store'
            $script:Queued[0].AssignmentFilterName | Should -Be 'New Filter'
            $script:Queued[0].AssignmentFilterType | Should -Be 'include'
        }

        It 'preserves the Store template filter when no override is supplied' {
            $Response = Invoke-ExecDeployAppTemplate -Request (New-DeployRequest @{ appName = 'Contoso Store' }) -TriggerMetadata $null

            $Response.StatusCode | Should -Be ([HttpStatusCode]::OK)
            $script:Queued[0].AssignmentFilterName | Should -Be 'Old Filter'
            $script:Queued[0].AssignmentFilterType | Should -Be 'exclude'
        }

        It 'removes the template filter keys when Do Not Assign overrides the assignment' {
            $Response = Invoke-ExecDeployAppTemplate -Request (New-DeployRequest @{ appName = 'Contoso Filtered'; AssignTo = 'On' }) -TriggerMetadata $null

            $Response.StatusCode | Should -Be ([HttpStatusCode]::OK)
            $script:Queued[0].assignTo | Should -Be 'On'
            $script:Queued[0].PSObject.Properties.Name | Should -Not -Contain 'AssignmentFilterName'
            $script:Queued[0].PSObject.Properties.Name | Should -Not -Contain 'AssignmentFilterType'
        }

        It 'ignores and removes a filter override alongside Do Not Assign' {
            $Response = Invoke-ExecDeployAppTemplate -Request (New-DeployRequest @{ appName = 'Contoso Filtered'; AssignTo = 'On'; AssignmentFilterName = 'New Filter'; AssignmentFilterType = 'exclude' }) -TriggerMetadata $null

            $Response.StatusCode | Should -Be ([HttpStatusCode]::OK)
            $script:Queued[0].PSObject.Properties.Name | Should -Not -Contain 'AssignmentFilterName'
            $script:Queued[0].PSObject.Properties.Name | Should -Not -Contain 'AssignmentFilterType'
        }
    }
}
