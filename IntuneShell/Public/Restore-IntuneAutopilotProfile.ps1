function Restore-IntuneAutopilotProfile
{
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('FullName')]
        [string[]]$Path,

        [string]$Name = '*',

        # EntraJoined or HybridJoined.
        [ValidateSet('EntraJoined', 'HybridJoined')]
        [string[]]$Category,

        [switch]$SkipAssignments,

        [string]$NamePrefix = '',

        [string]$NameSuffix = '',

        [ValidateSet('Skip', 'Rename', 'Overwrite')]
        [string]$ConflictAction = 'Skip'
    )

    begin
    {
        Confirm-GraphConnection -Scopes 'DeviceManagementServiceConfig.ReadWrite.All', 'Group.Read.All'
        $cache = @{}
        $create = { param($i, $n, $skip) Restore-IntuneAutopilotProfileObject -Item $i -Name $n -SkipAssignments:$skip }
    }

    process
    {
        foreach ($location in $Path)
        {
            foreach ($item in @(Import-IntuneBackupItem -Path $location -Type 'AutopilotProfile'))
            {
                if ($item.Name -notlike $Name) { continue }
                if ($Category -and $item.Category -notin $Category) { continue }

                Invoke-IntuneRestoreItem -Item $item -CollectionPath 'deviceManagement/windowsAutopilotDeploymentProfiles' -NameProperty 'displayName' `
                    -Create $create -Cache $cache -NamePrefix $NamePrefix -NameSuffix $NameSuffix -ConflictAction $ConflictAction `
                    -SkipAssignments:$SkipAssignments
            }
        }
    }
}
