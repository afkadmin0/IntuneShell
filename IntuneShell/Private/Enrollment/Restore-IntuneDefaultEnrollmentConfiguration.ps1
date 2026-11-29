function Restore-IntuneDefaultEnrollmentConfiguration
{
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]$Item,
        [Parameter(Mandatory)][hashtable]$Cache,
        [string]$BackupPath,
        [hashtable]$ReferenceCache
    )

    $common = @{ Type = $Item.Type; Category = $Item.Category; SourceId = $Item.SourceId; Path = $Item.File; Name = $Item.Name }

    try
    {
        if (-not $Cache.ContainsKey('enrollmentDefaults'))
        {
            $Cache['enrollmentDefaults'] = @(Invoke-IntuneGraphPaged -Beta -Path 'deviceManagement/deviceEnrollmentConfigurations' | Where-Object { $_['priority'] -eq 0 })
        }

        $odataType = [string]$Item.Policy['@odata.type']
        $kind = [string]$Item.Policy['deviceEnrollmentConfigurationType']
        $target = $Cache['enrollmentDefaults'] | Where-Object {
            [string]$_['@odata.type'] -eq $odataType -and
            (-not $kind -or -not $_['deviceEnrollmentConfigurationType'] -or [string]$_['deviceEnrollmentConfigurationType'] -eq $kind)
        } | Select-Object -First 1

        if (-not $target)
        {
            return New-IntuneOperationResult @common -Status 'Skipped' -Message 'This tenant has no default enrollment configuration of this kind.'
        }

        $targetId = [string]$target['id']
        if (-not $PSCmdlet.ShouldProcess($Item.Name, "Overwrite the tenant default ($targetId) with the backed up settings"))
        {
            return New-IntuneOperationResult @common -Status 'WhatIf' -Message 'The tenant default would be overwritten.'
        }

        [void](Restore-IntuneEnrollmentConfigurationObject -Item $Item -Name $Item.Name -BackupPath $BackupPath -ReferenceCache $ReferenceCache -UpdateId $targetId)
        New-IntuneOperationResult @common -Status 'Overwritten' -NewId $targetId -Message 'Applied to the existing tenant default.'
    }
    catch
    {
        Write-Warning "Failed to restore default enrollment configuration '$($Item.Name)': $($_.Exception.Message)"
        New-IntuneOperationResult @common -Status 'Failed' -Message $_.Exception.Message
    }
}
