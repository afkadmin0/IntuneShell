function Restore-IntuneAutopilotDevice
{
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('FullName')]
        [string[]]$Path,

        # Serial number, wildcards allowed.
        [string]$Name = '*',

        # Only devices with these group tags (use NoGroupTag for devices without one).
        [string[]]$Category,

        [switch]$UpdateExisting,

        # CSV with 'Device Serial Number' and 'Hardware Hash' columns, used to register devices that no longer exist in the tenant.
        [string]$HardwareHashPath
    )

    begin
    {
        Confirm-GraphConnection -Scopes 'DeviceManagementServiceConfig.ReadWrite.All'
        $state = @{}

        $hashes = @{}
        if ($HardwareHashPath)
        {
            $csvPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($HardwareHashPath)
            if (-not (Test-Path -LiteralPath $csvPath -PathType Leaf)) { throw "Hardware hash file '$HardwareHashPath' was not found." }

            $rows = @(Import-Csv -LiteralPath $csvPath)
            $columns = if ($rows.Count -gt 0) { $rows[0].PSObject.Properties.Name } else { @() }
            if ($rows.Count -gt 0 -and ('Device Serial Number' -notin $columns -or 'Hardware Hash' -notin $columns))
            {
                throw "'$HardwareHashPath' needs the columns 'Device Serial Number' and 'Hardware Hash'."
            }
            foreach ($row in $rows)
            {
                $serial = [string]$row.'Device Serial Number'
                $hash = [string]$row.'Hardware Hash'
                if ($serial -and $hash) { $hashes[$serial] = $hash }
            }
        }
    }

    process
    {
        foreach ($location in $Path)
        {
            foreach ($item in @(Import-IntuneBackupItem -Path $location -Type 'AutopilotDevice'))
            {
                if ($item.Name -notlike $Name) { continue }
                if ($Category -and $item.Category -notin $Category) { continue }

                Restore-IntuneAutopilotDeviceObject -Item $item -State $state -HardwareHash $hashes -UpdateExisting:$UpdateExisting
            }
        }
    }
}
