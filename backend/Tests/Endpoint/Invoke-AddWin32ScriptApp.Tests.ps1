# Pester tests for Invoke-AddWin32ScriptApp queue rows and assignment filter forwarding.

BeforeAll {
    $RepoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSCommandPath))
    ([PSObject].Assembly.GetType('System.Management.Automation.TypeAccelerators')).GetMethod('Add').Invoke(
        $null, @('HttpStatusCode', [System.Net.HttpStatusCode]))
    class HttpResponseContext { [int]$StatusCode; [object]$Body }

    function Resolve-CippBulkSelectedTenant { param($Request, $SelectedTenants) }
    function Get-CippTable { param($tablename) @{} }
    function Add-CIPPAzDataTableEntity { param($Entity, [switch]$Force) }
    function Write-LogMessage { param($headers, $API, $tenant, $message, $sev) }
    function Get-CippBulkStatusCode { param($Total, $Failed) [System.Net.HttpStatusCode]::OK }

    . (Join-Path $RepoRoot 'Modules/CIPPHTTP/Public/Entrypoints/HTTP Functions/Endpoint/Applications/Invoke-AddWin32ScriptApp.ps1')
}

Describe 'Invoke-AddWin32ScriptApp assignment filter' {
    BeforeEach {
        $script:Rows = [System.Collections.Generic.List[object]]::new()
        Mock Write-LogMessage { }
        Mock Resolve-CippBulkSelectedTenant { [pscustomobject]@{ defaultDomainName = 'north.example' } }
        Mock Add-CIPPAzDataTableEntity { $script:Rows.Add(($Entity.JSON | ConvertFrom-Json)) }
    }

    It 'copies the filter and defaults its type to include' {
        $Request = [pscustomobject]@{
            Params  = @{ CIPPEndpoint = 'AddWin32ScriptApp' }
            Headers = @{}
            Body    = [pscustomobject]@{
                ApplicationName = 'Contoso Script'; installScript = 'exit 0'
                AssignmentFilterName = ' Corp Devices '
            }
        }
        $null = Invoke-AddWin32ScriptApp -Request $Request

        $script:Rows[0].AssignmentFilterName | Should -BeExactly 'Corp Devices'
        $script:Rows[0].AssignmentFilterType | Should -BeExactly 'include'
    }

    It 'keeps the exclude filter type' {
        $Request = [pscustomobject]@{
            Params  = @{ CIPPEndpoint = 'AddWin32ScriptApp' }
            Headers = @{}
            Body    = [pscustomobject]@{
                ApplicationName = 'Contoso Script'; installScript = 'exit 0'
                AssignmentFilterName = 'Corp Devices'; AssignmentFilterType = 'exclude'
            }
        }
        $null = Invoke-AddWin32ScriptApp -Request $Request

        $script:Rows[0].AssignmentFilterType | Should -BeExactly 'exclude'
    }

    It 'omits the filter keys when the name is blank' {
        $Request = [pscustomobject]@{
            Params  = @{ CIPPEndpoint = 'AddWin32ScriptApp' }
            Headers = @{}
            Body    = [pscustomobject]@{
                ApplicationName = 'Contoso Script'; installScript = 'exit 0'
                AssignmentFilterName = ''; AssignmentFilterType = 'exclude'
            }
        }
        $null = Invoke-AddWin32ScriptApp -Request $Request

        $script:Rows[0].PSObject.Properties.Name | Should -Not -Contain 'AssignmentFilterName'
        $script:Rows[0].PSObject.Properties.Name | Should -Not -Contain 'AssignmentFilterType'
    }
}
