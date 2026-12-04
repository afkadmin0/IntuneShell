function Get-IntuneBackedUpPolicySettings
{
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)]
        [Alias('FullName')]
        [string]$Path,

        [string]$Name = '*',

        [ValidateSet('SettingsCatalog', 'DeviceConfiguration', 'EndpointSecurityIntent', 'GroupPolicyConfiguration', 'CompliancePolicy', 'RemediationScript', 'ReusableSetting', 'AutopilotProfile', 'EnrollmentConfiguration', 'AppleEnrollmentProfile', 'AppleUserInitiatedEnrollmentProfile', 'AndroidEnrollmentProfile')]
        [string[]]$Type,

        [string]$Category = '*',

        [switch]$SettingsOnly,

        [switch]$AssignmentsOnly,

        [string]$ReportPath,

        [switch]$Force,

        # Leave the generation time out of the report file.
        [switch]$NoTimestamps
    )

    if ($SettingsOnly -and $AssignmentsOnly) { throw 'Use either -SettingsOnly or -AssignmentsOnly, not both.' }

    if (-not $Type) { $Type = @('SettingsCatalog', 'DeviceConfiguration', 'EndpointSecurityIntent', 'GroupPolicyConfiguration', 'CompliancePolicy', 'RemediationScript', 'ReusableSetting', 'AutopilotProfile', 'EnrollmentConfiguration', 'AppleEnrollmentProfile', 'AppleUserInitiatedEnrollmentProfile', 'AndroidEnrollmentProfile') }

    $sections = New-Object System.Collections.Generic.List[object]
    $found = 0

    foreach ($item in @(Import-IntuneBackupItem -Path $Path -Type $Type | Sort-Object Type, Category, Name))
    {
        $category = [string]$item.Category
        if (-not $category) { $category = ([string]$item.Policy['@odata.type']) -replace '^#microsoft\.graph\.', '' }
        if ($item.Name -notlike $Name -or $category -notlike $Category) { continue }
        $found++

        $settings = @(Get-IntuneBackupSettingRow -Item $item)
        $assignments = @(Get-IntuneBackupAssignmentRow -Item $item)
        $assignmentView = @($assignments | Select-Object Target, Mode, Intent, Filter, Details)

        if ($SettingsOnly)
        {
            foreach ($row in $settings)
            {
                [pscustomobject]@{ Policy = $item.Name; Type = $item.Type; Category = $category; Setting = $row.Setting; Value = $row.Value }
            }
        }
        elseif ($AssignmentsOnly)
        {
            foreach ($row in $assignmentView)
            {
                [pscustomobject]@{ Policy = $item.Name; Type = $item.Type; Category = $category; Target = $row.Target; Mode = $row.Mode; Intent = $row.Intent; Filter = $row.Filter; Details = $row.Details }
            }
        }
        else
        {
            [pscustomobject]@{
                PSTypeName   = 'IntuneShell.BackedUpPolicySettings'
                Name         = $item.Name
                Type         = $item.Type
                Category     = $category
                SettingCount = $settings.Count
                AssignedTo   = Get-IntuneBackupAssignedToText -Assignment $assignments
                Settings     = $settings
                Assignments  = $assignmentView
                File         = $item.File
            }
        }

        if ($ReportPath)
        {
            $heading = '{0} ({1})' -f $item.Name, $item.Type
            if (-not $AssignmentsOnly) { $sections.Add(@{ Heading = "$heading - Settings"; Note = "Category: $category"; Rows = $settings }) }
            if (-not $SettingsOnly) { $sections.Add(@{ Heading = "$heading - Assignments"; Note = "Deployed to: $(Get-IntuneBackupAssignedToText -Assignment $assignments)"; Rows = $assignmentView }) }
        }
    }

    if ($found -eq 0) { Write-Warning "No matching policies were found in '$Path'." }

    if ($ReportPath -and $sections.Count -gt 0)
    {
        $report = Write-IntuneReportFile -Path $ReportPath -Title 'Intune backed up policy settings' -Section $sections.ToArray() -Force:$Force -NoTimestamps:$NoTimestamps
        Write-Information "Report written to $($report.FullName)" -InformationAction Continue
    }
}
