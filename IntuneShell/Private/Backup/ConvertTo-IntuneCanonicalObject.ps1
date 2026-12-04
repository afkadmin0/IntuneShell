function ConvertTo-IntuneCanonicalObject
{
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)][AllowNull()]$InputObject,

        # Name of the property that holds -InputObject; decides whether an array is sorted.
        [string]$PropertyName,

        [switch]$NoTimestamps
    )

    if ($InputObject -is [System.Collections.IDictionary])
    {
        $first = '@odata.type', 'id', 'name', 'displayName', 'description'
        $keys = [string[]]@($InputObject.get_Keys())
        [Array]::Sort($keys, [System.StringComparer]::Ordinal)
        $ordered = @(
            foreach ($key in $first) { if ($keys -ccontains $key) { $key } }
            foreach ($key in $keys) { if ($first -cnotcontains $key) { $key } }
        )

        $copy = [ordered]@{}
        foreach ($key in $ordered)
        {
            if ($key.EndsWith('@odata.context')) { continue }
            if ($NoTimestamps -and $key.EndsWith('DateTime') -and (Test-IntuneTimestampProperty -Name $key)) { continue }
            $value = $InputObject[$key]
            # Only objects and arrays need work; skipping the call for plain values saves a lot of time.
            if ($null -eq $value -or $value -is [string] -or $value -is [ValueType]) { $copy[$key] = $value }
            else { $copy[$key] = ConvertTo-IntuneCanonicalObject -InputObject $value -PropertyName $key -NoTimestamps:$NoTimestamps }
        }
        return $copy
    }

    if ($null -eq $InputObject -or $InputObject -is [string] -or $InputObject -isnot [System.Collections.IEnumerable]) { return $InputObject }

    $items = [object[]]@(foreach ($element in $InputObject)
        {
            if ($null -eq $element -or $element -is [string] -or $element -is [ValueType]) { $element }
            else { ConvertTo-IntuneCanonicalObject -InputObject $element -NoTimestamps:$NoTimestamps }
        })

    if ($items.Count -gt 1 -and $PropertyName)
    {
        # Collections of objects: property name -> what identifies an element ('/' separates nested properties).
        $identityPaths = switch ($PropertyName)
        {
            'assignments' { 'target/@odata.type', 'target/groupId', 'target/collectionId', 'intent', 'target/deviceAndAppManagementAssignmentFilterId', 'id' }
            'relationships' { 'targetId', '@odata.type', 'id' }
            'settings' { 'settingInstance/settingDefinitionId', 'definitionId' }
            'children' { 'settingDefinitionId' }
            'definitionValues' { 'definition/id', 'id' }
            # Only label and type: restoring a custom ADMX setting relies on the relative order of presentations that share both.
            'presentationValues' { 'presentation/label', 'presentation/type' }
            'groupPolicyUploadedLanguageFiles' { 'languageCode', 'fileName' }
            'scheduledActionsForRule' { 'ruleName', 'id' }
            'scheduledActionConfigurations' { 'actionType', 'gracePeriodHours', 'notificationTemplateId', 'id' }
            'localizedNotificationMessages' { 'locale', 'id' }
            '_notificationTemplates' { 'id' }
            '_referencingPolicies' { 'id' }
        }
        # Collections of plain values that are really sets.
        $isValueSet = $PropertyName -in 'roleScopeTagIds', 'notificationTemplates', 'notificationMessageCCList', 'selectedMobileAppIds'

        if ($isValueSet -or $identityPaths)
        {
            $sortable = $true
            $sortKeys = [string[]]::new($items.Count)
            for ($i = 0; $i -lt $items.Count; $i++)
            {
                if ($isValueSet) { $identity = [string]$items[$i] }
                else
                {
                    $parts = @(foreach ($path in $identityPaths)
                        {
                            $value = $items[$i]
                            foreach ($segment in $path.Split('/')) { $value = if ($value -is [System.Collections.IDictionary]) { $value[$segment] } else { $null } }
                            [string]$value
                        })
                    # An unrelated array that happens to have the same name is left alone.
                    if (-not ($parts -join '')) { $sortable = $false; break }
                    $identity = $parts -join [char]1
                }
                # The original position breaks ties.
                $sortKeys[$i] = '{0}{1}{2:D8}' -f $identity, [char]1, $i
            }
            if ($sortable) { [Array]::Sort([Array]$sortKeys, [Array]$items, [System.Collections.IComparer][System.StringComparer]::Ordinal) }
        }
    }

    if ($PropertyName -eq 'settings')
    {
        # Settings Catalog numbers its settings by position ("0", "1", ...), so adding one renumbers others. Not needed to restore.
        foreach ($item in $items)
        {
            if ($item -is [System.Collections.IDictionary] -and $item.Contains('settingInstance') -and [string]$item['id'] -match '^\d+$') { $item.Remove('id') }
        }
    }

    , $items
}
