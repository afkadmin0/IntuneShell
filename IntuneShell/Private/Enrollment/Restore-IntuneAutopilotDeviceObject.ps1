function Restore-IntuneAutopilotDeviceObject
{
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]$Item,
        [Parameter(Mandatory)][hashtable]$State,
        [hashtable]$HardwareHash = @{},
        [switch]$UpdateExisting
    )

    $common = @{ Type = $Item.Type; Category = $Item.Category; SourceId = $Item.SourceId; Path = $Item.File; Name = $Item.Name }

    try
    {
        if (-not $State.ContainsKey('Existing'))
        {
            $existing = New-Object System.Collections.Hashtable ([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($device in @(Invoke-IntuneGraphPaged -Beta -Path 'deviceManagement/windowsAutopilotDeviceIdentities'))
            {
                $key = [string]$device['serialNumber']
                if ($key -and -not $existing.ContainsKey($key)) { $existing[$key] = $device }
            }
            $State['Existing'] = $existing
        }

        $serial = [string]$Item.Policy['serialNumber']
        if (-not $serial) { $serial = [string]$Item.Name }

        if ($State['Existing'].ContainsKey($serial))
        {
            $current = $State['Existing'][$serial]

            # An empty group tag, user or addressable name is a real value; an empty display name just means "the default".
            $wanted = [ordered]@{
                groupTag            = [string]$Item.Policy['groupTag']
                userPrincipalName   = [string]$Item.Policy['userPrincipalName']
                addressableUserName = [string]$Item.Policy['addressableUserName']
            }
            if ([string]$Item.Policy['displayName']) { $wanted['displayName'] = [string]$Item.Policy['displayName'] }

            $differs = @($wanted.Keys | Where-Object { [string]$current[$_] -ne $wanted[$_] })
            if ($differs.Count -eq 0)
            {
                return New-IntuneOperationResult @common -Status 'Skipped' -Message 'Already registered with the same group tag, user and name.'
            }
            if (-not $UpdateExisting)
            {
                return New-IntuneOperationResult @common -Status 'Skipped' `
                    -Message "Already registered, but these differ from the backup: $($differs -join ', '). Use -UpdateExisting to re-apply the backed up values."
            }

            $summary = (@($differs | ForEach-Object { "$_='$($current[$_])' -> '$($wanted[$_])'" }) -join '; ')
            if (-not $PSCmdlet.ShouldProcess($serial, "Update Autopilot device properties ($summary)"))
            {
                return New-IntuneOperationResult @common -Status 'WhatIf' -Message $summary
            }

            Invoke-IntuneGraphRequest -Method POST -Path "deviceManagement/windowsAutopilotDeviceIdentities/$($current['id'])/updateDeviceProperties" -Body $wanted | Out-Null
            return New-IntuneOperationResult @common -Status 'Updated' -NewId ([string]$current['id']) -Message $summary
        }

        # Not registered in this tenant: registering needs the hardware hash.
        $hash = [string]$Item.Policy['hardwareIdentifier']
        if (-not $hash -and $HardwareHash.ContainsKey($serial)) { $hash = [string]$HardwareHash[$serial] }
        if (-not $hash)
        {
            return New-IntuneOperationResult @common -Status 'Skipped' `
                -Message 'Not registered in this tenant, and the backup has no hardware hash (Graph does not return it). Supply it with -HardwareHashPath (a Get-WindowsAutopilotInfo CSV).'
        }

        if (-not $PSCmdlet.ShouldProcess($serial, 'Register Autopilot device'))
        {
            return New-IntuneOperationResult @common -Status 'WhatIf'
        }

        $body = [ordered]@{
            '@odata.type'             = '#microsoft.graph.importedWindowsAutopilotDeviceIdentity'
            serialNumber              = $serial
            hardwareIdentifier        = $hash
            groupTag                  = [string]$Item.Policy['groupTag']
            productKey                = [string]$Item.Policy['productKey']
            assignedUserPrincipalName = [string]$Item.Policy['userPrincipalName']
            state                     = [ordered]@{
                '@odata.type'        = 'microsoft.graph.importedWindowsAutopilotDeviceIdentityState'
                deviceImportStatus   = 'pending'
                deviceRegistrationId = ''
                deviceErrorCode      = 0
                deviceErrorName      = ''
            }
        }
        $created = Invoke-IntuneGraphRequest -Method POST -Path 'deviceManagement/importedWindowsAutopilotDeviceIdentities' -Body $body
        New-IntuneOperationResult @common -Status 'Created' -NewId ([string]$created['id']) `
            -Message 'Import submitted; the registration completes asynchronously and can take several minutes.'
    }
    catch
    {
        Write-Warning "Failed to restore Autopilot device '$($Item.Name)': $($_.Exception.Message)"
        New-IntuneOperationResult @common -Status 'Failed' -Message $_.Exception.Message
    }
}
