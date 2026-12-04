function Export-IntuneAndroidEnrollmentBackup
{
    # Android Enterprise enrollment profiles (Devices > Enrollment > Android: corporate-owned dedicated / fully managed / work profile).
    # The enrollment token, its QR code and the Wi-Fi password are secrets that would let anyone holding the backup enroll a device or
    # join the network, so they are removed. Create a fresh token after a restore.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path
    )

    $base = Join-Path (Join-Path $Path 'Enrollment') 'Android'
    $secrets = @('tokenValue', 'qrCodeContent', 'qrCodeImage', 'wifiPassword')

    foreach ($androidProfile in @(Invoke-IntuneGraphPaged -Beta -Path 'deviceManagement/androidDeviceOwnerEnrollmentProfiles' | Get-IntuneStableOrder))
    {
        $name = [string]$androidProfile['displayName']
        $id = [string]$androidProfile['id']

        $mode = [string]$androidProfile['enrollmentMode']
        $category = if ($mode) { $mode.Substring(0, 1).ToUpperInvariant() + $mode.Substring(1) } else { 'DeviceOwner' }

        try
        {
            $object = ConvertTo-IntuneGraphObject -InputObject $androidProfile

            $removed = New-Object System.Collections.Generic.List[string]
            foreach ($secret in $secrets)
            {
                if (-not $object.Contains($secret)) { continue }
                if ($object[$secret]) { $removed.Add($secret) }
                [void]$object.Remove($secret)
            }
            $message = $null
            if ($removed.Count -gt 0) { $message = "Not backed up because they are secrets: $($removed -join ', '). Create a new enrollment token after a restore." }

            $file = Export-IntuneBackupItem -Directory (Join-Path $base $category) -Type 'AndroidEnrollmentProfile' -Category $category -Name $name -Object $object
            New-IntuneOperationResult -Type 'AndroidEnrollmentProfile' -Category $category -Name $name -SourceId $id -Status 'Exported' -Message $message -Path $file.FullName
        }
        catch
        {
            Write-Warning "Failed to back up Android enrollment profile '$name': $($_.Exception.Message)"
            New-IntuneOperationResult -Type 'AndroidEnrollmentProfile' -Category $category -Name $name -SourceId $id -Status 'Failed' -Message $_.Exception.Message
        }
    }
}
