function Start-IntuneBackup
{
    [CmdletBinding(SupportsShouldProcess)]
    param(
        # Default: .\IntuneBackup_<date-time>, or .\IntuneBackup with -NoTimestamps.
        [Parameter(Position = 0)]
        [string]$Path,

        [ValidateSet('SettingsCatalog', 'DeviceConfiguration', 'EndpointSecurity', 'ReusableSettings', 'AdmxFiles', 'AdministrativeTemplates', 'CompliancePolicies', 'Remediations', 'Autopilot', 'Enrollment')]
        [string[]]$Include,

        [ValidateSet('SettingsCatalog', 'DeviceConfiguration', 'EndpointSecurity', 'ReusableSettings', 'AdmxFiles', 'AdministrativeTemplates', 'CompliancePolicies', 'Remediations', 'Autopilot', 'Enrollment')]
        [string[]]$Exclude,

        [switch]$IncludeApplications,

        # Also back up the Windows Autopilot registered devices (serial numbers, group tags, assigned users). Not part of the default run:
        # the list can be large and identifies individual devices and users.
        [switch]$IncludeDevices,

        [string]$ApplicationName = '*',

        [string]$ApplicationPackagePath,

        [switch]$SkipAssignments,

        [switch]$Compress,

        # Write into a folder that is not empty. Files of an earlier backup in it are replaced.
        [switch]$Force,

        # Leave timestamps out of every file written, so that version control only shows real changes: the backup and creation times,
        # the timestamps Intune maintains itself (createdDateTime, lastModifiedDateTime, ...), the signed-in account and the text of
        # error messages. Dates that are configured settings, such as install deadlines, are kept.
        [switch]$NoTimestamps,

        # With -Force into an earlier backup: delete the files of objects that have since been deleted or renamed in Intune.
        [switch]$RemoveDeleted
    )

    $started = Get-Date
    if (-not $PSBoundParameters.ContainsKey('Path'))
    {
        # The folder name is part of every file path, so it has to stay the same with -NoTimestamps.
        $folder = if ($NoTimestamps) { 'IntuneBackup' } else { 'IntuneBackup_{0}' -f $started.ToString('yyyyMMdd-HHmmss') }
        $Path = Join-Path $PWD.Path $folder
    }
    $root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path).TrimEnd('\', '/')

    if ($ApplicationPackagePath)
    {
        if (-not (Test-Path -LiteralPath $ApplicationPackagePath)) { throw "Application package path '$ApplicationPackagePath' was not found." }
        $IncludeApplications = $true
    }

    $policyCategories = @('SettingsCatalog', 'DeviceConfiguration', 'EndpointSecurity', 'ReusableSettings', 'AdmxFiles', 'AdministrativeTemplates', 'CompliancePolicies', 'Remediations', 'Autopilot', 'Enrollment')
    $selected = @($policyCategories | Where-Object { (-not $Include -or $_ -in $Include) -and $_ -notin $Exclude })

    if ($selected.Count -eq 0 -and -not $IncludeApplications -and -not $IncludeDevices) { throw 'Nothing to back up: every category is excluded.' }

    if (Test-Path -LiteralPath $root)
    {
        if (-not $Force -and @(Get-ChildItem -LiteralPath $root -Force).Count -gt 0)
        {
            throw "'$root' already contains files. Choose another path or use -Force."
        }
    }
    if ($Compress -and -not $Force -and (Test-Path -LiteralPath "$root.zip"))
    {
        throw "'$root.zip' already exists. Choose another path or use -Force."
    }

    if (-not $PSCmdlet.ShouldProcess($root, 'Back up Intune configuration')) { return }

    $scopes = @('Group.Read.All')
    # Autopilot also reads the Settings Catalog (device preparation policies), so only a lone 'Enrollment' run can do without it.
    if (@($selected | Where-Object { $_ -ne 'Enrollment' }).Count -gt 0) { $scopes += 'DeviceManagementConfiguration.Read.All' }
    if ($selected -contains 'Autopilot' -or $selected -contains 'Enrollment' -or $IncludeDevices) { $scopes += 'DeviceManagementServiceConfig.Read.All' }
    if ($IncludeApplications) { $scopes += 'DeviceManagementApps.Read.All' }
    Confirm-GraphConnection -Scopes $scopes

    [void][System.IO.Directory]::CreateDirectory($root)

    $steps = New-Object System.Collections.Generic.List[object]
    foreach ($category in $selected)
    {
        switch ($category)
        {
            'SettingsCatalog' { $steps.Add(@{ Name = $category; Run = { Export-IntuneSettingsCatalogBackup -Path $root -Scope SettingsCatalog -SkipAssignments:$SkipAssignments } }) }
            'DeviceConfiguration' { $steps.Add(@{ Name = $category; Run = { Export-IntuneDeviceConfigurationBackup -Path $root -SkipAssignments:$SkipAssignments } }) }
            'EndpointSecurity'
            {
                # Antivirus, Disk encryption, Firewall, EDR, Attack surface reduction, Account protection, App Control for Business, ...
                $steps.Add(@{ Name = $category; Run = { Export-IntuneSettingsCatalogBackup -Path $root -Scope EndpointSecurity -SkipAssignments:$SkipAssignments } })
                $steps.Add(@{ Name = 'EndpointSecurityLegacy'; Run = { Export-IntuneEndpointSecurityIntentBackup -Path $root -SkipAssignments:$SkipAssignments } })
            }
            'ReusableSettings' { $steps.Add(@{ Name = $category; Run = { Export-IntuneReusableSettingBackup -Path $root } }) }
            'AdmxFiles' { $steps.Add(@{ Name = $category; Run = { Export-IntuneAdmxFileBackup -Path $root } }) }
            'AdministrativeTemplates' { $steps.Add(@{ Name = $category; Run = { Export-IntuneGroupPolicyBackup -Path $root -SkipAssignments:$SkipAssignments } }) }
            'CompliancePolicies' { $steps.Add(@{ Name = $category; Run = { Export-IntuneCompliancePolicyBackup -Path $root -SkipAssignments:$SkipAssignments } }) }
            'Remediations' { $steps.Add(@{ Name = $category; Run = { Export-IntuneRemediationScriptBackup -Path $root -SkipAssignments:$SkipAssignments } }) }
            'Autopilot'
            {
                # Deployment profiles, plus the Settings Catalog based Autopilot device preparation policies.
                $steps.Add(@{ Name = $category; Run = { Export-IntuneAutopilotProfileBackup -Path $root -SkipAssignments:$SkipAssignments } })
                $steps.Add(@{ Name = 'AutopilotDevicePreparation'; Run = { Export-IntuneSettingsCatalogBackup -Path $root -Scope Enrollment -SkipAssignments:$SkipAssignments } })
            }
            'Enrollment'
            {
                # Enrollment Status Page, restrictions, limits, Windows Hello, notifications, Apple (ADE, user-initiated) and Android Enterprise
                # profiles. Separate steps, so a platform that is not set up in the tenant cannot take the others down with it.
                $steps.Add(@{ Name = 'EnrollmentConfigurations'; Run = { Export-IntuneEnrollmentConfigurationBackup -Path $root -SkipAssignments:$SkipAssignments } })
                $steps.Add(@{ Name = 'AppleAutomatedDeviceEnrollment'; Run = { Export-IntuneAppleEnrollmentBackup -Path $root -Scope AutomatedDeviceEnrollment -SkipAssignments:$SkipAssignments } })
                $steps.Add(@{ Name = 'AppleUserInitiatedEnrollment'; Run = { Export-IntuneAppleEnrollmentBackup -Path $root -Scope UserInitiated -SkipAssignments:$SkipAssignments } })
                $steps.Add(@{ Name = 'AndroidDeviceOwnerEnrollment'; Run = { Export-IntuneAndroidEnrollmentBackup -Path $root } })
            }
        }
    }
    if ($IncludeApplications)
    {
        $steps.Add(@{
                Name = 'Applications'
                Run  = { Export-IntuneApplicationBackup -Path $root -Name $ApplicationName -PackagePath $ApplicationPackagePath -SkipAssignments:$SkipAssignments }
            })
    }

    if ($IncludeDevices)
    {
        $steps.Add(@{ Name = 'AutopilotDevices'; Run = { Export-IntuneAutopilotDeviceBackup -Path $root } })
    }

    $results = New-Object System.Collections.Generic.List[object]
    $categories = New-Object System.Collections.Generic.List[object]
    $written = @{}
    $completeSteps = New-Object System.Collections.Generic.List[string]
    $index = 0

    # Group names looked up earlier in this session may be out of date by now.
    $script:IntuneLookupCache = @{}
    $script:IntuneBackupRun = @{
        NoTimestamps = [bool]$NoTimestamps
        Files        = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        StepFiles    = $null
    }

    try
    {
        foreach ($step in $steps)
        {
            Write-Progress -Activity 'Intune backup' -Status $step.Name -PercentComplete (100 * $index / $steps.Count)
            $index++

            $script:IntuneBackupRun.StepFiles = New-Object System.Collections.Generic.List[string]
            $categoryError = $null
            $categoryResults = @()
            try
            {
                $categoryResults = @(& $step.Run)
            }
            catch
            {
                $categoryError = $_.Exception.Message
                Write-Warning "Category '$($step.Name)' was skipped: $categoryError"
            }

            foreach ($result in $categoryResults) { $results.Add($result) }
            $failed = @($categoryResults | Where-Object Status -eq 'Failed').Count
            $categories.Add([pscustomobject]@{
                    Category = $step.Name
                    Exported = @($categoryResults | Where-Object Status -eq 'Exported').Count
                    Failed   = $failed
                    Error    = $categoryError
                })

            $written[$step.Name] = $script:IntuneBackupRun.StepFiles.ToArray()
            $filtered = $step.Name -eq 'Applications' -and $ApplicationName -ne '*'
            if (-not $categoryError -and $failed -eq 0 -and -not $filtered) { $completeSteps.Add($step.Name) }
        }
    }
    finally
    {
        $script:IntuneBackupRun = $null
    }
    Write-Progress -Activity 'Intune backup' -Completed

    $context = Get-MgContext -ErrorAction SilentlyContinue
    $module = $MyInvocation.MyCommand.Module
    $prefix = $root + [System.IO.Path]::DirectorySeparatorChar

    # Reads the previous manifest.json, so it has to run before the new one is written.
    $fileIndex = Update-IntuneBackupFileIndex -Root $root -Written $written -CompleteStep $completeSteps.ToArray() -TenantId $context.TenantId -RemoveDeleted:$RemoveDeleted

    # Error messages carry request IDs and times, which would show up as a change on every run.
    $failureText = 'Failed; see the warnings of the export run.'

    $manifestItems = [object[]]@($results | ForEach-Object {
            [ordered]@{
                type     = $_.Type
                category = $_.Category
                name     = $_.Name
                id       = $_.SourceId
                status   = $_.Status
                message  = if ($NoTimestamps -and $_.Status -eq 'Failed') { $failureText } else { $_.Message }
                file     = if ($_.Path -and $_.Path.StartsWith($prefix)) { $_.Path.Substring($prefix.Length).Replace('\', '/') } else { $_.Path }
            }
        })
    $itemKeys = [string[]]@($manifestItems | ForEach-Object { $_.type, $_.category, $_.name, $_.id -join [char]1 })
    if ($manifestItems.Count -gt 1) { [Array]::Sort([Array]$itemKeys, [Array]$manifestItems, [System.Collections.IComparer][System.StringComparer]::Ordinal) }

    $manifest = [ordered]@{ schemaVersion = 2 }
    if (-not $NoTimestamps) { $manifest['createdAt'] = $started.ToUniversalTime().ToString('o') }
    $manifest['moduleVersion'] = if ($module) { $module.Version.ToString() } else { 'unknown' }
    $manifest['tenantId'] = $context.TenantId
    # Not a timestamp, but with -NoTimestamps left out too: it changes with whoever runs the export.
    if (-not $NoTimestamps) { $manifest['account'] = $context.Account }
    $manifest['options'] = [ordered]@{
        categories          = $selected
        includeApplications = [bool]$IncludeApplications
        includeDevices      = [bool]$IncludeDevices
        applicationName     = $ApplicationName
        packagePath         = $ApplicationPackagePath
        skipAssignments     = [bool]$SkipAssignments
        noTimestamps        = [bool]$NoTimestamps
    }
    $manifest['categories'] = @($categories | ForEach-Object {
            [ordered]@{
                Category = $_.Category
                Exported = $_.Exported
                Failed   = $_.Failed
                Error    = if ($NoTimestamps -and $_.Error) { $failureText } else { $_.Error }
            }
        })
    $manifest['items'] = $manifestItems
    $manifest['files'] = $fileIndex.Files

    $manifestJson = (ConvertTo-IntuneJson -InputObject (ConvertTo-IntuneGraphObject -InputObject $manifest)) + "`n"
    [System.IO.File]::WriteAllText((Join-Path $root 'manifest.json'), $manifestJson, (New-Object System.Text.UTF8Encoding($false)))

    $finalPath = $root
    if ($Compress)
    {
        if ($NoTimestamps)
        {
            # A zip stores the write time of every file in it.
            foreach ($file in @(Get-ChildItem -LiteralPath $root -Recurse -File)) { $file.LastWriteTime = New-Object datetime 1980, 1, 2 }
        }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zip = "$root.zip"
        if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
        [System.IO.Compression.ZipFile]::CreateFromDirectory($root, $zip)
        Remove-Item -LiteralPath $root -Recurse -Force
        $finalPath = $zip
    }

    [pscustomobject]@{
        PSTypeName = 'IntuneShell.BackupSummary'
        Path       = $finalPath
        TenantId   = $context.TenantId
        Exported   = @($results | Where-Object Status -eq 'Exported').Count
        Failed     = @($results | Where-Object Status -eq 'Failed').Count
        Categories = $categories.ToArray()
        Results    = $results.ToArray()
        Removed    = $fileIndex.Removed
        Duration   = (Get-Date) - $started
    }
}
