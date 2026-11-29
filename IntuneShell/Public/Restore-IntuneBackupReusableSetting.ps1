function Restore-IntuneBackupReusableSetting
{
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('FullName')]
        [string[]]$Path,

        [string]$Name = '*',

        # Only groups of these areas, e.g. Firewall, AttackSurfaceReduction, EndpointPrivilegeManagement.
        [string[]]$Category,

        [string]$NamePrefix = '',

        [string]$NameSuffix = '',

        [ValidateSet('Skip', 'Rename', 'Overwrite')]
        [string]$ConflictAction = 'Skip'
    )

    begin
    {
        Confirm-GraphConnection -Scopes 'DeviceManagementConfiguration.ReadWrite.All'
        $cache = @{}
        $create = { param($i, $n, $skip) Restore-IntuneReusableSettingObject -Item $i -Name $n }
    }

    process
    {
        foreach ($location in $Path)
        {
            foreach ($item in @(Import-IntuneBackupItem -Path $location -Type 'ReusableSetting'))
            {
                if ($item.Name -notlike $Name) { continue }
                if ($Category -and $item.Category -notin $Category) { continue }

                Invoke-IntuneRestoreItem -Item $item -CollectionPath 'deviceManagement/reusablePolicySettings' -NameProperty 'displayName' `
                    -Create $create -Cache $cache -NamePrefix $NamePrefix -NameSuffix $NameSuffix -ConflictAction $ConflictAction
            }
        }
    }
}
