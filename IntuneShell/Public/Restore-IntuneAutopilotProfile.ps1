function Restore-IntuneAutopilotProfile
{
    # Restores everything Start-IntuneBackup saves under 'Autopilot': the deployment profiles (Autopilot v1) and the
    # Settings Catalog based device preparation policies (Autopilot v2).
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('FullName')]
        [string[]]$Path,

        [string]$Name = '*',

        # EntraJoined or HybridJoined (deployment profiles), or DevicePreparation (device preparation policies).
        [ValidateSet('EntraJoined', 'HybridJoined', 'DevicePreparation')]
        [string[]]$Category,

        [switch]$SkipAssignments,

        [string]$NamePrefix = '',

        [string]$NameSuffix = '',

        [ValidateSet('Skip', 'Rename', 'Overwrite')]
        [string]$ConflictAction = 'Skip'
    )

    begin
    {
        $profileCategories = @('EntraJoined', 'HybridJoined')
        $wantProfiles = -not $Category -or @($Category | Where-Object { $_ -in $profileCategories }).Count -gt 0
        $wantPreparation = -not $Category -or $Category -contains 'DevicePreparation'

        $scopes = @('Group.Read.All')
        if ($wantProfiles) { $scopes += 'DeviceManagementServiceConfig.ReadWrite.All' }
        if ($wantPreparation) { $scopes += 'DeviceManagementConfiguration.ReadWrite.All' }
        Confirm-GraphConnection -Scopes $scopes

        $types = @()
        if ($wantProfiles) { $types += 'AutopilotProfile' }
        if ($wantPreparation) { $types += 'SettingsCatalog' }

        $cache = @{}
        $referenceCache = @{}
    }

    process
    {
        foreach ($location in $Path)
        {
            foreach ($item in @(Import-IntuneBackupItem -Path $location -Type $types))
            {
                if ($item.Name -notlike $Name) { continue }

                if ($item.Type -eq 'SettingsCatalog')
                {
                    # Only the device preparation policies; other Settings Catalog policies belong to Restore-IntuneConfigurationPolicy.
                    if ($item.Category -ne 'AutopilotDevicePreparation') { continue }

                    $collection = 'deviceManagement/configurationPolicies'; $nameProperty = 'name'
                    $create = { param($i, $n, $skip) Restore-IntuneSettingsCatalogPolicy -Item $i -Name $n -SkipAssignments:$skip -BackupPath $location -ReferenceCache $referenceCache }
                }
                else
                {
                    if ($Category -and $item.Category -notin $Category) { continue }

                    $collection = 'deviceManagement/windowsAutopilotDeploymentProfiles'; $nameProperty = 'displayName'
                    $create = { param($i, $n, $skip) Restore-IntuneAutopilotProfileObject -Item $i -Name $n -SkipAssignments:$skip }
                }

                $result = Invoke-IntuneRestoreItem -Item $item -CollectionPath $collection -NameProperty $nameProperty -Create $create -Cache $cache `
                    -NamePrefix $NamePrefix -NameSuffix $NameSuffix -ConflictAction $ConflictAction -SkipAssignments:$SkipAssignments
                $result

                if ($item.Type -eq 'SettingsCatalog' -and $result.NewId)
                {
                    Write-Warning "Device preparation policy '$($result.Name)': the device security group is not part of the backup. Set it in the Intune admin center."
                }
            }
        }
    }
}
