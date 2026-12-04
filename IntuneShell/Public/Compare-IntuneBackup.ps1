function Compare-IntuneBackup
{
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)]
        [string]$ReferencePath,

        [Parameter(Mandatory, Position = 1)]
        [string]$DifferencePath,

        [string]$Name = '*',

        [ValidateSet('SettingsCatalog', 'DeviceConfiguration', 'EndpointSecurityIntent', 'GroupPolicyConfiguration', 'CompliancePolicy', 'RemediationScript', 'AdmxFile', 'Application', 'ReusableSetting', 'AutopilotProfile', 'EnrollmentConfiguration', 'AppleEnrollmentProfile', 'AppleUserInitiatedEnrollmentProfile', 'AndroidEnrollmentProfile', 'AutopilotDevice')]
        [string[]]$Type,

        [switch]$PoliciesOnly,

        [switch]$AppsOnly,

        [switch]$IncludeUnchanged,

        [switch]$FullValues,

        [string]$ReportPath,

        [switch]$Force,

        # Leave the generation time out of the report file.
        [switch]$NoTimestamps
    )

    if ($PoliciesOnly -and $AppsOnly) { throw 'Use either -PoliciesOnly or -AppsOnly, not both.' }

    # Policies = everything except applications (configuration, endpoint security, reusable settings, compliance, remediations, ADMX files, enrollment).
    $allTypes = @('SettingsCatalog', 'DeviceConfiguration', 'EndpointSecurityIntent', 'GroupPolicyConfiguration', 'CompliancePolicy', 'RemediationScript', 'AdmxFile', 'Application', 'ReusableSetting', 'AutopilotProfile', 'EnrollmentConfiguration', 'AppleEnrollmentProfile', 'AppleUserInitiatedEnrollmentProfile', 'AndroidEnrollmentProfile', 'AutopilotDevice')

    # Autopilot devices (opt-in backup, can be thousands of items) are only compared when asked for with -Type AutopilotDevice.
    $defaultTypes = @($allTypes | Where-Object { $_ -ne 'AutopilotDevice' })
    $scope = if ($PoliciesOnly) { @($defaultTypes | Where-Object { $_ -ne 'Application' }) } elseif ($AppsOnly) { @('Application') } else { $null }
    if ($scope -and $Type) { $Type = @($Type | Where-Object { $_ -in $scope }) }
    elseif ($scope) { $Type = $scope }

    $import = @{}
    if ($PSBoundParameters.ContainsKey('Type') -or $scope)
    {
        if (@($Type).Count -eq 0) { throw 'The -Type values do not match -PoliciesOnly / -AppsOnly.' }
        $import['Type'] = $Type
    }
    else
    {
        $import['Type'] = $defaultTypes
    }

    $reference = @(Import-IntuneBackupItem -Path $ReferencePath @import | Where-Object { $_.Name -like $Name })
    $difference = @(Import-IntuneBackupItem -Path $DifferencePath @import | Where-Object { $_.Name -like $Name })

    # A backup made with -SkipAssignments has no assignments; comparing them with a full backup would flag everything.
    $skipFlag = {
        param($location)
        $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($location)
        $manifest = Join-Path $resolved 'manifest.json'
        if (-not (Test-Path -LiteralPath $manifest -PathType Leaf)) { return $false }
        try { [bool](([System.IO.File]::ReadAllText($manifest) | ConvertFrom-Json).options.skipAssignments) } catch { $false }
    }
    $compareAssignments = -not ((& $skipFlag $ReferencePath) -or (& $skipFlag $DifferencePath))
    if (-not $compareAssignments) { Write-Warning 'At least one backup was made with -SkipAssignments; assignments are not compared.' }

    # Match items: same type + source ID first, then same type + name.
    $remaining = New-Object System.Collections.Generic.List[object]
    $remaining.AddRange($difference)
    $pairs = New-Object System.Collections.Generic.List[object]
    $unmatched = New-Object System.Collections.Generic.List[object]

    foreach ($item in $reference)
    {
        $match = $null
        if ($item.SourceId) { $match = $remaining | Where-Object { $_.Type -eq $item.Type -and $_.SourceId -eq $item.SourceId } | Select-Object -First 1 }
        if ($match) { [void]$remaining.Remove($match); $pairs.Add(@{ Reference = $item; Difference = $match }) }
        else { $unmatched.Add($item) }
    }
    $removed = New-Object System.Collections.Generic.List[object]
    foreach ($item in $unmatched)
    {
        $match = $remaining | Where-Object { $_.Type -eq $item.Type -and $_.Name -eq $item.Name } | Select-Object -First 1
        if ($match) { [void]$remaining.Remove($match); $pairs.Add(@{ Reference = $item; Difference = $match }) }
        else { $removed.Add($item) }
    }

    $categoryOf = {
        param($item)
        $category = [string]$item.Category
        if (-not $category) { $category = ([string]$item.Policy['@odata.type']) -replace '^#microsoft\.graph\.', '' }
        $category
    }
    $clip = {
        param($text)
        if ($FullValues -or $text.Length -le 200) { $text } else { $text.Substring(0, 200) + '...' }
    }

    $results = New-Object System.Collections.Generic.List[object]
    $add = {
        param($item, $change, $area, $label, $before, $after)
        $results.Add([pscustomobject]@{
                PSTypeName = 'IntuneShell.BackupDifference'
                Type       = $item.Type
                Category   = & $categoryOf $item
                Name       = $item.Name
                Change     = $change
                Area       = $area
                Item       = $label
                Reference  = & $clip ([string]$before)
                Difference = & $clip ([string]$after)
            })
    }

    foreach ($item in $removed) { & $add $item 'Removed' 'Item' $item.Name 'Present' '' }
    foreach ($item in $remaining) { & $add $item 'Added' 'Item' $item.Name '' 'Present' }

    $unchanged = 0
    foreach ($pair in $pairs)
    {
        $left = $pair.Reference
        $right = $pair.Difference
        $count = $results.Count

        if ($left.Name -ne $right.Name) { & $add $left 'Modified' 'Name' 'Name' $left.Name $right.Name }

        # An item backed up with -NoTimestamps has no service timestamps; they are not a difference to one that has them.
        $undated = -not $left.Envelope['_backupMeta']['backedUpAt'] -or -not $right.Envelope['_backupMeta']['backedUpAt']

        foreach ($d in @(Compare-IntuneBackupRowSet -Reference @(Get-IntuneBackupSettingRow -Item $left) -Difference @(Get-IntuneBackupSettingRow -Item $right) -KeyProperty Setting -LabelProperty Setting -ValueProperty Value))
        {
            if ($undated -and (Test-IntuneTimestampProperty -Name ($d.Item -split '\.')[-1])) { continue }
            & $add $left $d.Change 'Setting' $d.Item $d.Reference $d.Difference
        }

        if ($compareAssignments)
        {
            foreach ($d in @(Compare-IntuneBackupRowSet -Reference @(Get-IntuneBackupAssignmentRow -Item $left) -Difference @(Get-IntuneBackupAssignmentRow -Item $right) -ValueProperty Summary))
            {
                & $add $left $d.Change 'Assignment' $d.Item $d.Reference $d.Difference
            }
        }

        if ($left.Type -eq 'Application')
        {
            foreach ($d in @(Compare-IntuneBackupRowSet -Reference @(Get-IntuneBackupRelationshipRow -Item $left) -Difference @(Get-IntuneBackupRelationshipRow -Item $right) -ValueProperty Details))
            {
                & $add $left $d.Change 'Relationship' $d.Item $d.Reference $d.Difference
            }
        }

        if ($results.Count -eq $count)
        {
            $unchanged++
            if ($IncludeUnchanged) { & $add $left 'Unchanged' 'Item' $left.Name '' '' }
        }
    }

    $ordered = @($results | Sort-Object Type, Name, @{ Expression = { switch ($_.Area) { 'Item' { 0 } 'Name' { 1 } 'Setting' { 2 } 'Assignment' { 3 } default { 4 } } } }, Item)

    if ($ReportPath)
    {
        $changed = @($ordered | Where-Object { $_.Change -ne 'Unchanged' })
        $summary = @(
            [pscustomobject]@{ Metric = 'Items only in reference (removed)'; Count = $removed.Count }
            [pscustomobject]@{ Metric = 'Items only in difference (added)'; Count = $remaining.Count }
            [pscustomobject]@{ Metric = 'Items modified'; Count = @($changed | Where-Object { $_.Area -ne 'Item' } | Select-Object -ExpandProperty Name -Unique).Count }
            [pscustomobject]@{ Metric = 'Items unchanged'; Count = $unchanged }
            [pscustomobject]@{ Metric = 'Individual differences'; Count = $changed.Count }
        )
        $note = "Reference: $ReferencePath. Difference: $DifferencePath. Removed = only in reference, Added = only in difference."
        $sections = @(
            @{ Heading = 'Summary'; Note = $note; Rows = $summary }
            @{ Heading = 'Differences'; Rows = $ordered | Select-Object Type, Category, Name, Change, Area, Item, Reference, Difference }
        )
        $report = Write-IntuneReportFile -Path $ReportPath -Title 'Intune backup comparison' -Section $sections -Force:$Force -NoTimestamps:$NoTimestamps
        Write-Information "Report written to $($report.FullName)" -InformationAction Continue
    }

    $ordered
}
