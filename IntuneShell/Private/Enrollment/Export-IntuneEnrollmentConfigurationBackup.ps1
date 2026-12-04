function Export-IntuneEnrollmentConfigurationBackup
{
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [switch]$SkipAssignments
    )

    $base = Join-Path (Join-Path $Path 'Enrollment') 'EnrollmentConfigurations'
    $guidPattern = '[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}'

    foreach ($configuration in @(Invoke-IntuneGraphPaged -Beta -Path 'deviceManagement/deviceEnrollmentConfigurations' | Get-IntuneStableOrder))
    {
        $name = [string]$configuration['displayName']
        $id = [string]$configuration['id']
        $category = Get-IntuneEnrollmentConfigurationCategory -ODataType ([string]$configuration['@odata.type'])

        try
        {
            $object = ConvertTo-IntuneGraphObject -InputObject $configuration

            $assignments = @()
            if (-not $SkipAssignments)
            {
                try
                {
                    $assignments = @(Invoke-IntuneGraphPaged -Beta -Path "deviceManagement/deviceEnrollmentConfigurations/$id/assignments")
                }
                catch
                {
                    # The tenant-wide defaults apply to everyone and may not expose an assignments collection.
                    if ($configuration['priority'] -ne 0) { throw }
                    Write-Verbose "Default enrollment configuration '$name' has no readable assignments: $($_.Exception.Message)"
                }
            }

            # An enrollment notification only references its message templates ("Email_<guid>", "Push_<guid>"); save the templates too.
            $extra = @{}
            $message = $null
            if ($object['notificationTemplates'])
            {
                $templates = New-Object System.Collections.Generic.List[object]
                $unreadable = 0
                foreach ($reference in @($object['notificationTemplates']))
                {
                    $templateId = $null
                    if ([string]$reference -match $guidPattern) { $templateId = $Matches[0] }
                    if (-not $templateId) { continue }

                    try
                    {
                        $templates.Add((Invoke-IntuneGraphRequest -Path ('deviceManagement/notificationMessageTemplates/{0}?$expand=localizedNotificationMessages' -f $templateId)))
                    }
                    catch
                    {
                        $unreadable++
                        Write-Verbose "Could not read notification template '$templateId' of '$name': $($_.Exception.Message)"
                    }
                }
                if ($templates.Count -gt 0) { $extra['_notificationTemplates'] = $templates.ToArray() }
                if ($unreadable -gt 0) { $message = "$unreadable notification template(s) could not be read and are not part of the backup." }
            }

            $file = Export-IntuneBackupItem -Directory (Join-Path $base $category) -Type 'EnrollmentConfiguration' -Category $category -Name $name -Object $object -Assignment $assignments -Extra $extra
            New-IntuneOperationResult -Type 'EnrollmentConfiguration' -Category $category -Name $name -SourceId $id -Status 'Exported' -Message $message -Path $file.FullName
        }
        catch
        {
            Write-Warning "Failed to back up enrollment configuration '$name': $($_.Exception.Message)"
            New-IntuneOperationResult -Type 'EnrollmentConfiguration' -Category $category -Name $name -SourceId $id -Status 'Failed' -Message $_.Exception.Message
        }
    }
}
