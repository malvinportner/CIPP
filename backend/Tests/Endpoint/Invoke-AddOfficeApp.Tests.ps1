# Pester tests for Invoke-AddOfficeApp assignment filter forwarding.

BeforeAll {
    $RepoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSCommandPath))
    ([PSObject].Assembly.GetType('System.Management.Automation.TypeAccelerators')).GetMethod('Add').Invoke(
        $null, @('HttpStatusCode', [System.Net.HttpStatusCode]))
    class HttpResponseContext { [int]$StatusCode; [object]$Body }

    function Resolve-CippBulkSelectedTenant { param($Request, $SelectedTenants) $SelectedTenants }
    function New-GraphGetRequest {
        param($Uri, $tenantid)
        if ($Uri -like '*assignmentFilters*') { return $script:Filters }
        @()
    }
    function New-GraphPostRequest { param($Uri, $tenantid, $Body, $Type) $script:PostCount++; [pscustomobject]@{ id = 'office-1' } }
    function Get-CIPPOfficeAppBody {
        [CmdletBinding()]
        param($Config)
        [pscustomobject]@{ '@odata.type' = '#microsoft.graph.officeSuiteApp' }
    }
    function Set-CIPPAssignedApplication { param($GroupName, $ExcludeGroup, $ExcludeGroupIds, $ExcludeGroupNames, $Intent, $AppType, $ApplicationId, $TenantFilter, $GroupIds, $AssignmentMode, $AssignmentDirection, $APIName, $Headers, $AssignmentFilterName, $AssignmentFilterType) }
    function Write-LogMessage { param($headers, $API, $tenant, $message, $Sev, $LogData) }
    function Get-CippException { param($Exception) @{ NormalizedError = "$Exception" } }

    . (Join-Path $RepoRoot 'Modules/CIPPCore/Public/Get-CippBulkStatusCode.ps1')
    . (Join-Path $RepoRoot 'Modules/CIPPCore/Public/Find-CIPPAssignmentFilter.ps1')
    . (Join-Path $RepoRoot 'Modules/CIPPHTTP/Public/Entrypoints/HTTP Functions/Endpoint/Applications/Invoke-AddOfficeApp.ps1')

    function New-OfficeRequest {
        param([hashtable]$Body)
        [pscustomobject]@{
            Params  = @{ CIPPEndpoint = 'AddOfficeApp' }
            Headers = @{}
            Body    = [pscustomobject](@{ selectedTenants = @([pscustomobject]@{ defaultDomainName = 'contoso.onmicrosoft.com' }); AssignTo = 'AllDevices' } + $Body)
        }
    }
}

Describe 'Invoke-AddOfficeApp assignment filter' {
    BeforeEach {
        $script:PostCount = 0
        $script:Filters = @([pscustomobject]@{ id = 'filter-1'; displayName = 'Corp Devices' })
        Mock Write-LogMessage { }
        Mock Set-CIPPAssignedApplication { }
    }

    It 'forwards the filter name and exclude type' {
        $null = Invoke-AddOfficeApp -Request (New-OfficeRequest @{ AssignmentFilterName = ' Corp Devices '; AssignmentFilterType = 'exclude' })

        Should -Invoke Set-CIPPAssignedApplication -Times 1 -Exactly -ParameterFilter {
            $AssignmentFilterName -eq 'Corp Devices' -and $AssignmentFilterType -eq 'exclude'
        }
    }

    It 'defaults the filter type to include when it is blank' {
        $null = Invoke-AddOfficeApp -Request (New-OfficeRequest @{ AssignmentFilterName = 'Corp Devices' })

        Should -Invoke Set-CIPPAssignedApplication -Times 1 -Exactly -ParameterFilter {
            $AssignmentFilterName -eq 'Corp Devices' -and $AssignmentFilterType -eq 'include'
        }
    }

    It 'does not bind filter parameters when the name is blank' {
        $null = Invoke-AddOfficeApp -Request (New-OfficeRequest @{ AssignmentFilterName = ''; AssignmentFilterType = 'exclude' })

        Should -Invoke Set-CIPPAssignedApplication -Times 1 -Exactly -ParameterFilter {
            $null -eq $AssignmentFilterName -and $null -eq $AssignmentFilterType
        }
    }

    It 'fails before creating the app when the filter does not exist' {
        $script:Filters = @()
        $Response = Invoke-AddOfficeApp -Request (New-OfficeRequest @{ AssignmentFilterName = 'Missing Filter' })

        $Response.StatusCode | Should -Be ([System.Net.HttpStatusCode]::InternalServerError)
        $script:PostCount | Should -Be 0
        Should -Invoke Set-CIPPAssignedApplication -Times 0 -Exactly
    }
}
