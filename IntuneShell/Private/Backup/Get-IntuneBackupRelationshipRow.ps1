function Get-IntuneBackupRelationshipRow
{
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Item)

    foreach ($relationship in $Item.Envelope['relationships'])
    {
        if ($null -eq $relationship) { continue }

        $kind = ([string]$relationship['@odata.type']) -replace '^#microsoft\.graph\.', ''
        $targetName = [string]$relationship['targetDisplayName']
        $target = if ($targetName) { $targetName } else { [string]$relationship['targetId'] }
        $direction = [string]$relationship['targetType']

        $parts = @()
        if ($direction) { $parts += 'Direction={0}' -f $direction }
        if ($relationship['dependencyType']) { $parts += 'DependencyType={0}' -f $relationship['dependencyType'] }
        if ($relationship['supersedenceType']) { $parts += 'SupersedenceType={0}' -f $relationship['supersedenceType'] }

        [pscustomobject]@{
            Relationship = $kind
            Target       = $target
            Details      = ($parts -join '; ')
            Label        = '{0}: {1}' -f $kind, $target
            Key          = '{0}|{1}|{2}' -f $kind, $direction, $target
        }
    }
}
