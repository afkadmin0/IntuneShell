function Get-IntuneBackedUpAppSettings
{
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)]
        [Alias('FullName')]
        [string]$Path,

        [string]$Name = '*',

        [switch]$SettingsOnly,

        [switch]$AssignmentsOnly,

        [string]$ReportPath,

        [switch]$Force,

        # Leave the generation time out of the report file.
        [switch]$NoTimestamps
    )

    if ($SettingsOnly -and $AssignmentsOnly) { throw 'Use either -SettingsOnly or -AssignmentsOnly, not both.' }

    $sections = New-Object System.Collections.Generic.List[object]
    $found = 0

    foreach ($item in @(Import-IntuneBackupItem -Path $Path -Type 'Application' | Sort-Object Name))
    {
        if ($item.Name -notlike $Name) { continue }
        $found++

        $appType = ([string]$item.Policy['@odata.type']) -replace '^#microsoft\.graph\.', ''
        $settings = @(Get-IntuneBackupSettingRow -Item $item)
        $assignments = @(Get-IntuneBackupAssignmentRow -Item $item)
        $assignmentView = @($assignments | Select-Object Target, Mode, Intent, Filter, Details)
        $relationships = @(Get-IntuneBackupRelationshipRow -Item $item | Select-Object Relationship, Target, Details)

        if ($SettingsOnly)
        {
            foreach ($row in $settings) { [pscustomobject]@{ App = $item.Name; AppType = $appType; Setting = $row.Setting; Value = $row.Value } }
        }
        elseif ($AssignmentsOnly)
        {
            foreach ($row in $assignmentView)
            {
                [pscustomobject]@{ App = $item.Name; AppType = $appType; Target = $row.Target; Mode = $row.Mode; Intent = $row.Intent; Filter = $row.Filter; Details = $row.Details }
            }
        }
        else
        {
            [pscustomobject]@{
                PSTypeName    = 'IntuneShell.BackedUpAppSettings'
                Name          = $item.Name
                AppType       = $appType
                Publisher     = [string]$item.Policy['publisher']
                Version       = [string]$item.Policy['displayVersion']
                AssignedTo    = Get-IntuneBackupAssignedToText -Assignment $assignments
                Assignments   = $assignmentView
                Relationships = $relationships
                Settings      = $settings
                File          = $item.File
            }
        }

        if ($ReportPath)
        {
            $heading = '{0} ({1})' -f $item.Name, $appType
            if (-not $AssignmentsOnly) { $sections.Add(@{ Heading = "$heading - Settings"; Rows = $settings }) }
            if (-not $SettingsOnly)
            {
                $sections.Add(@{ Heading = "$heading - Assignments"; Note = "Deployed to: $(Get-IntuneBackupAssignedToText -Assignment $assignments)"; Rows = $assignmentView })
                if ($relationships.Count -gt 0) { $sections.Add(@{ Heading = "$heading - Relationships"; Rows = $relationships }) }
            }
        }
    }

    if ($found -eq 0) { Write-Warning "No matching applications were found in '$Path'." }

    if ($ReportPath -and $sections.Count -gt 0)
    {
        $report = Write-IntuneReportFile -Path $ReportPath -Title 'Intune backed up application settings' -Section $sections.ToArray() -Force:$Force -NoTimestamps:$NoTimestamps
        Write-Information "Report written to $($report.FullName)" -InformationAction Continue
    }
}
