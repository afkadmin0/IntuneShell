function Get-IntuneBackupItems
{
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)]
        [Alias('FullName')]
        [string]$Path,

        [ValidateSet('SettingsCatalog', 'DeviceConfiguration', 'EndpointSecurityIntent', 'GroupPolicyConfiguration', 'CompliancePolicy', 'RemediationScript', 'AdmxFile', 'Application', 'ReusableSetting', 'AutopilotProfile', 'EnrollmentConfiguration', 'AppleEnrollmentProfile', 'AppleUserInitiatedEnrollmentProfile', 'AndroidEnrollmentProfile', 'AutopilotDevice')]
        [string[]]$Type,

        [string]$Name = '*',

        [string]$Category = '*',

        [string]$ReportPath,

        [switch]$Force,

        # Leave the generation time and the backup times out of the report file.
        [switch]$NoTimestamps
    )

    $root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path).TrimEnd('\', '/')
    $prefix = $root + [System.IO.Path]::DirectorySeparatorChar

    $import = @{ Path = $Path }
    if ($Type) { $import['Type'] = $Type }

    $summaries = foreach ($item in @(Import-IntuneBackupItem @import))
    {
        $category = [string]$item.Category
        if (-not $category) { $category = ([string]$item.Policy['@odata.type']) -replace '^#microsoft\.graph\.', '' }

        if ($item.Name -notlike $Name -or $category -notlike $Category) { continue }

        $assignments = @(Get-IntuneBackupAssignmentRow -Item $item)
        $file = if ($item.File.StartsWith($prefix)) { $item.File.Substring($prefix.Length) } else { $item.File }

        [pscustomobject]@{
            PSTypeName  = 'IntuneShell.BackupItemSummary'
            Type        = $item.Type
            Category    = $category
            Name        = $item.Name
            Assignments = $assignments.Count
            AssignedTo  = Get-IntuneBackupAssignedToText -Assignment $assignments
            BackedUpAt  = [string]$item.Envelope['_backupMeta']['backedUpAt']
            SourceId    = $item.SourceId
            File        = $file
        }
    }
    $summaries = @($summaries | Sort-Object Type, Category, Name)

    if ($summaries.Count -eq 0) { Write-Warning "No matching backup items were found in '$Path'." }

    if ($ReportPath)
    {
        $counts = @($summaries | Group-Object Type | Sort-Object Name | ForEach-Object { [pscustomobject]@{ Type = $_.Name; Items = $_.Count } })
        $columns = @('Type', 'Category', 'Name', 'AssignedTo', 'BackedUpAt', 'File')
        if ($NoTimestamps) { $columns = @($columns | Where-Object { $_ -ne 'BackedUpAt' }) }
        $sections = @(
            @{ Heading = 'Summary'; Note = "Backup: $root. $($summaries.Count) item(s)."; Rows = $counts }
            @{ Heading = 'Items'; Rows = $summaries | Select-Object $columns }
        )
        $report = Write-IntuneReportFile -Path $ReportPath -Title 'Intune backup contents' -Section $sections -Force:$Force -NoTimestamps:$NoTimestamps
        Write-Information "Report written to $($report.FullName)" -InformationAction Continue
    }

    $summaries
}
