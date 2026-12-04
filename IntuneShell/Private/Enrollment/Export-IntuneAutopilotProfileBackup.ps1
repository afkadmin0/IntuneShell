function Export-IntuneAutopilotProfileBackup
{
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [switch]$SkipAssignments
    )

    $directory = Join-Path (Join-Path $Path 'Enrollment') 'AutopilotDeploymentProfiles'

    foreach ($autopilotProfile in @(Invoke-IntuneGraphPaged -Beta -Path 'deviceManagement/windowsAutopilotDeploymentProfiles' | Get-IntuneStableOrder))
    {
        $name = [string]$autopilotProfile['displayName']
        $id = [string]$autopilotProfile['id']

        $odataType = [string]$autopilotProfile['@odata.type']
        $category = if ($odataType -like '*activeDirectoryWindowsAutopilotDeploymentProfile') { 'HybridJoined' }
        elseif ($odataType -like '*azureADWindowsAutopilotDeploymentProfile') { 'EntraJoined' }
        else { 'Other' }

        try
        {
            $object = ConvertTo-IntuneGraphObject -InputObject $autopilotProfile

            $assignments = @()
            if (-not $SkipAssignments)
            {
                $assignments = @(Invoke-IntuneGraphPaged -Beta -Path "deviceManagement/windowsAutopilotDeploymentProfiles/$id/assignments")
            }

            $file = Export-IntuneBackupItem -Directory $directory -Type 'AutopilotProfile' -Category $category -Name $name -Object $object -Assignment $assignments
            New-IntuneOperationResult -Type 'AutopilotProfile' -Category $category -Name $name -SourceId $id -Status 'Exported' -Path $file.FullName
        }
        catch
        {
            Write-Warning "Failed to back up Autopilot deployment profile '$name': $($_.Exception.Message)"
            New-IntuneOperationResult -Type 'AutopilotProfile' -Category $category -Name $name -SourceId $id -Status 'Failed' -Message $_.Exception.Message
        }
    }
}
