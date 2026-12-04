function Export-IntuneAutopilotDeviceBackup
{
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path
    )

    $base = Join-Path (Join-Path $Path 'Enrollment') 'AutopilotDevices'

    foreach ($device in @(Invoke-IntuneGraphPaged -Beta -Path 'deviceManagement/windowsAutopilotDeviceIdentities' | Get-IntuneStableOrder))
    {
        $id = [string]$device['id']
        $name = [string]$device['serialNumber']
        if (-not $name) { $name = [string]$device['displayName'] }
        if (-not $name) { $name = $id }

        $groupTag = [string]$device['groupTag']
        $category = if ($groupTag) { $groupTag } else { 'NoGroupTag' }

        try
        {
            $object = ConvertTo-IntuneGraphObject -InputObject $device
            $directory = Join-Path $base (ConvertTo-IntuneSafeFileName -Name $category)

            $file = Export-IntuneBackupItem -Directory $directory -Type 'AutopilotDevice' -Category $category -Name $name -Object $object
            New-IntuneOperationResult -Type 'AutopilotDevice' -Category $category -Name $name -SourceId $id -Status 'Exported' -Path $file.FullName
        }
        catch
        {
            Write-Warning "Failed to back up Autopilot device '$name': $($_.Exception.Message)"
            New-IntuneOperationResult -Type 'AutopilotDevice' -Category $category -Name $name -SourceId $id -Status 'Failed' -Message $_.Exception.Message
        }
    }
}
