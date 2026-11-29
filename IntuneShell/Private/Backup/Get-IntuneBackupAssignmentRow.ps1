function Get-IntuneBackupAssignmentRow
{
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Item)

    foreach ($assignment in $Item.Assignments)
    {
        if ($null -eq $assignment) { continue }

        $target = $assignment['target']
        $targetType = [string]$target['@odata.type']
        $groupId = [string]$target['groupId']
        $targetId = $groupId
        $mode = 'Include'

        if ($targetType -like '*exclusionGroupAssignmentTarget') { $mode = 'Exclude' }

        if ($targetType -like '*GroupAssignmentTarget')
        {
            $groupName = $null
            if ($Item.AssignmentGroups -and $groupId) { $groupName = $Item.AssignmentGroups[$groupId] }
            $label = if ($groupName) { 'Group: {0}' -f $groupName } else { 'Group: {0}' -f $groupId }
        }
        elseif ($targetType -like '*allDevicesAssignmentTarget') { $label = 'All devices' }
        elseif ($targetType -like '*allLicensedUsersAssignmentTarget') { $label = 'All users' }
        elseif ($targetType -like '*configurationManagerCollectionAssignmentTarget')
        {
            $targetId = [string]$target['collectionId']
            $label = 'Configuration Manager collection: {0}' -f $targetId
        }
        else { $label = $targetType -replace '^#microsoft\.graph\.', '' }

        $filter = ''
        $filterType = [string]$target['deviceAndAppManagementAssignmentFilterType']
        $filterId = [string]$target['deviceAndAppManagementAssignmentFilterId']
        if ($filterId -and $filterType -and $filterType -ne 'none') { $filter = '{0}: {1}' -f $filterType, $filterId }

        $intent = [string]$assignment['intent']

        $detailRows = @(ConvertTo-IntuneFlatSetting -InputObject $assignment -ExcludeKey 'target', 'source', 'sourceId', 'intent' |
            Where-Object { $_.Setting -ne '@odata.type' -and $_.Setting -notlike '*.@odata.type' })
        $details = (@($detailRows | ForEach-Object { '{0}={1}' -f $_.Setting, $_.Value }) -join '; ')

        $summaryParts = @()
        if ($intent) { $summaryParts += 'Intent={0}' -f $intent }
        if ($filter) { $summaryParts += 'Filter={0}' -f $filter }
        if ($details) { $summaryParts += $details }

        if ($summaryParts.Count -eq 0) { $summaryParts += 'Assigned' }

        [pscustomobject]@{
            Target  = $label
            Mode    = $mode
            Intent  = $intent
            Filter  = $filter
            Details = $details
            Label   = '{0} ({1})' -f $label, $mode
            Summary = ($summaryParts -join '; ')
            Key     = '{0}|{1}|{2}' -f $mode, $targetType, $targetId
        }
    }
}
