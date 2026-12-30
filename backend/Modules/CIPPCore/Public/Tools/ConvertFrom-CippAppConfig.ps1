function ConvertFrom-CippAppConfig {
    <#
    .SYNOPSIS
        Parses an Intune app template's per-app config, tolerating older templates that carry two
        spellings of the same key ('AssignTo' and 'assignTo').
    .DESCRIPTION
        ConvertFrom-Json maps JSON onto a PSObject, whose members are case-insensitive, so it
        throws outright when one object holds two names differing only by case:

            Cannot convert the JSON string because it contains keys with different casing.
            Please use the -AsHashTable switch instead. The key that was attempted to be added
            to the existing key 'AssignTo' was 'assignTo'.

        -AsHashTable, which that message recommends, is not a fix on its own - it returns BOTH
        keys, so collapsing them into any case-insensitive dictionary resolves last-key-wins. That
        is the worse failure: a stale 'assignTo' of 'On' silently beats the 'AssignTo' the operator
        picked and the app deploys unassigned, with no error anywhere.

        So collapse deliberately: on a collision the canonical spelling wins, unless it is the one
        carrying no value.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Json
    )

    begin {
        # Canonical casing, matching the template editor form field names in
        # CippAppTemplateDrawer.jsx - that form is the source of truth for a config.
        $CanonicalKeys = @('AssignTo', 'customGroup', 'excludeGroup', 'applicationName', 'AssignmentFilterName', 'AssignmentFilterType')
    }

    process {
        if ([string]::IsNullOrWhiteSpace($Json)) { return $null }

        $Parsed = $Json | ConvertFrom-Json -Depth 100 -AsHashtable
        $Config = [ordered]@{}

        foreach ($Key in $Parsed.Keys) {
            if (-not $Config.Contains($Key)) {
                $Config[$Key] = $Parsed[$Key]
                continue
            }
            # $Config is case-insensitive, so Contains() hits on a key already present under a
            # different casing. Canonical spelling wins when it carries a value; when the
            # existing value is the empty one, the non-empty value fills it regardless of order.
            $ExistingKey = foreach ($Candidate in $Config.Keys) {
                if ($Candidate -ieq $Key) { $Candidate; break }
            }
            $IncomingIsCanonical = $Key -cin $CanonicalKeys
            $ExistingIsCanonical = $ExistingKey -cin $CanonicalKeys
            $IncomingEmpty = [string]::IsNullOrWhiteSpace([string]$Parsed[$Key])
            $ExistingEmpty = [string]::IsNullOrWhiteSpace([string]$Config[$ExistingKey])
            if ($IncomingEmpty) { continue }
            if ($ExistingEmpty) {
                if ($ExistingIsCanonical -and -not $IncomingIsCanonical) {
                    $Config[$ExistingKey] = $Parsed[$Key]
                } else {
                    $Config.Remove($ExistingKey)
                    $Config[$Key] = $Parsed[$Key]
                }
                continue
            }
            if ($IncomingIsCanonical -and -not $ExistingIsCanonical) {
                $Config.Remove($ExistingKey)
                $Config[$Key] = $Parsed[$Key]
            }
        }

        return [PSCustomObject]$Config
    }
}
