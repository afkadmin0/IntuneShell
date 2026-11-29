function Restore-IntuneEnrollmentConfiguration
{
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('FullName')]
        [string[]]$Path,

        [string]$Name = '*',

        # Only these kinds, e.g. EnrollmentStatusPage, PlatformRestrictions, DeviceLimits, WindowsHelloForBusiness, EnrollmentNotifications.
        [string[]]$Category,

        [switch]$IncludeDefault,

        [switch]$SkipAssignments,

        [string]$NamePrefix = '',

        [string]$NameSuffix = '',

        [ValidateSet('Skip', 'Rename', 'Overwrite')]
        [string]$ConflictAction = 'Skip'
    )

    begin
    {
        Confirm-GraphConnection -Scopes 'DeviceManagementServiceConfig.ReadWrite.All', 'DeviceManagementApps.Read.All', 'Group.Read.All'
        $cache = @{}
        $referenceCache = @{}
    }

    process
    {
        foreach ($location in $Path)
        {
            $create = {
                param($i, $n, $skip)
                Restore-IntuneEnrollmentConfigurationObject -Item $i -Name $n -SkipAssignments:$skip -BackupPath $location -ReferenceCache $referenceCache
            }

            foreach ($item in @(Import-IntuneBackupItem -Path $location -Type 'EnrollmentConfiguration'))
            {
                if ($item.Name -notlike $Name) { continue }
                if ($Category -and $item.Category -notin $Category) { continue }

                if ($item.Policy['priority'] -eq 0)
                {
                    if (-not $IncludeDefault)
                    {
                        New-IntuneOperationResult -Type $item.Type -Category $item.Category -Name $item.Name -SourceId $item.SourceId -Path $item.File -Status 'Skipped' `
                            -Message 'Tenant-wide default; use -IncludeDefault to apply its settings to the default of this tenant.'
                        continue
                    }
                    Restore-IntuneDefaultEnrollmentConfiguration -Item $item -Cache $cache -BackupPath $location -ReferenceCache $referenceCache
                    continue
                }

                Invoke-IntuneRestoreItem -Item $item -CollectionPath 'deviceManagement/deviceEnrollmentConfigurations' -NameProperty 'displayName' `
                    -Create $create -Cache $cache -NamePrefix $NamePrefix -NameSuffix $NameSuffix -ConflictAction $ConflictAction `
                    -SkipAssignments:$SkipAssignments
            }
        }
    }
}
