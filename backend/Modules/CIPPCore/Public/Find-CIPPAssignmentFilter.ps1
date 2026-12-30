function Find-CIPPAssignmentFilter {
    <#
    .SYNOPSIS
        Finds an Intune assignment filter by display name.
    .DESCRIPTION
        Prefers an exact case-insensitive display-name match before falling back to wildcard
        matching, and escapes brackets so names such as '[Corp] Windows' match literally.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [string]$TenantFilter
    )

    $Name = $Name.Trim()
    $AllFilters = New-GraphGetRequest -uri 'https://graph.microsoft.com/beta/deviceManagement/assignmentFilters' -tenantid $TenantFilter
    foreach ($Filter in @($AllFilters)) {
        if ($Filter.displayName -eq $Name) { return $Filter }
    }
    $Pattern = $Name -replace '\[', '`[' -replace '\]', '`]'
    foreach ($Filter in @($AllFilters)) {
        if ($Filter.displayName -like $Pattern) { return $Filter }
    }
    return $null
}
