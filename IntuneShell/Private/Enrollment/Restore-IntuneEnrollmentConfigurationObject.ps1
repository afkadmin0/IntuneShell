function Restore-IntuneEnrollmentConfigurationObject
{
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Item,
        [Parameter(Mandatory)][string]$Name,
        [switch]$SkipAssignments,
        [string]$BackupPath,
        [hashtable]$ReferenceCache,
        [string]$UpdateId
    )

    if (-not $ReferenceCache) { $ReferenceCache = @{} }

    $body = ConvertTo-IntuneGraphObject -InputObject $Item.Policy
    # The priority is assigned by Intune (a new configuration goes last), so the original order is not restored.
    Remove-IntuneProperty -InputObject $body -Name 'id', 'createdDateTime', 'lastModifiedDateTime', 'version', 'priority', 'assignments'

    # Enrollment Status Page: the apps it waits for are referenced by ID; point them at the same-named apps in this tenant.
    if ($body['selectedMobileAppIds'])
    {
        $ids = $null
        if ($BackupPath)
        {
            try
            {
                $ids = Get-IntuneReferenceIdMap -BackupPath $BackupPath -BackupType 'Application' -CollectionPath 'deviceAppManagement/mobileApps' `
                    -NameProperty 'displayName' -Cache $ReferenceCache
            }
            catch { Write-Warning "'$Name': the apps in this tenant could not be listed ($($_.Exception.Message)); the app references were left unchanged." }
        }

        if ($ids)
        {
            $kept = New-Object System.Collections.Generic.List[string]
            foreach ($appId in @($body['selectedMobileAppIds']))
            {
                $appId = [string]$appId
                if ($ids.Present.Contains($appId)) { $kept.Add($appId) }
                elseif ($ids.Remap.ContainsKey($appId)) { $kept.Add([string]$ids.Remap[$appId]) }
                else { Write-Warning "'$Name': app $appId is not in this tenant and was removed from the list of apps the Enrollment Status Page waits for." }
            }
            $body['selectedMobileAppIds'] = $kept.ToArray()
        }
    }

    if ($UpdateId)
    {
        # The name and the type identify the default; only its settings are applied.
        Remove-IntuneProperty -InputObject $body -Name 'displayName'
        Invoke-IntuneGraphRequest -Method PATCH -Path "deviceManagement/deviceEnrollmentConfigurations/$UpdateId" -Body $body | Out-Null
        return $UpdateId
    }

    # Enrollment notifications point at message templates ("Email_<guid>", "Push_<guid>"); recreate the saved templates first.
    if ($body['notificationTemplates'])
    {
        $templateMap = @{}
        foreach ($template in @($Item.Envelope['_notificationTemplates']))
        {
            if ($template -isnot [System.Collections.IDictionary] -or -not $template['id']) { continue }

            $templateBody = [ordered]@{ '@odata.type' = '#microsoft.graph.notificationMessageTemplate'; displayName = [string]$template['displayName'] }
            foreach ($key in 'description', 'defaultLocale', 'brandingOptions', 'roleScopeTagIds')
            {
                if ($null -ne $template[$key]) { $templateBody[$key] = $template[$key] }
            }
            $newTemplate = Invoke-IntuneGraphRequest -Method POST -Path 'deviceManagement/notificationMessageTemplates' -Body $templateBody
            $newTemplateId = [string]$newTemplate['id']

            foreach ($message in @($template['localizedNotificationMessages']))
            {
                if ($message -isnot [System.Collections.IDictionary]) { continue }
                $messageBody = ConvertTo-IntuneGraphObject -InputObject $message
                Remove-IntuneProperty -InputObject $messageBody -Name 'id', 'lastModifiedDateTime'
                Invoke-IntuneGraphRequest -Method POST -Path "deviceManagement/notificationMessageTemplates/$newTemplateId/localizedNotificationMessages" -Body $messageBody | Out-Null
            }
            $templateMap[[string]$template['id']] = $newTemplateId
        }

        $references = New-Object System.Collections.Generic.List[string]
        foreach ($reference in @($body['notificationTemplates']))
        {
            $text = [string]$reference
            $match = $null
            foreach ($oldId in $templateMap.Keys)
            {
                if ($text -like "*$oldId*") { $match = $oldId; break }
            }
            if ($match) { $references.Add(($text -replace [regex]::Escape($match), $templateMap[$match])) }
            else { Write-Warning "'$Name': notification template '$text' is not part of the backup and was left out." }
        }
        $body['notificationTemplates'] = $references.ToArray()
    }

    $body['displayName'] = $Name
    $created = Invoke-IntuneGraphRequest -Method POST -Path 'deviceManagement/deviceEnrollmentConfigurations' -Body $body
    $newId = [string]$created['id']

    if (-not $SkipAssignments)
    {
        Set-IntuneObjectAssignment -AssignPath "deviceManagement/deviceEnrollmentConfigurations/$newId/assign" -BodyProperty 'enrollmentConfigurationAssignments' `
            -Name $Name -Assignment $Item.Assignments -GroupMap $Item.AssignmentGroups
    }

    $newId
}
