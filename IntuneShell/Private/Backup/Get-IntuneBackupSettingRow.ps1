function Get-IntuneBackupSettingRow
{
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Item)

    $policy = $Item.Policy
    $invariant = [System.Globalization.CultureInfo]::InvariantCulture

    switch ($Item.Type)
    {
        'SettingsCatalog'
        {
            ConvertTo-IntuneFlatSetting -InputObject $policy -OnlyKey 'description', 'platforms', 'technologies', 'roleScopeTagIds'
            foreach ($setting in $policy['settings'])
            {
                if ($setting['settingInstance']) { Get-IntuneSettingInstanceRow -Instance $setting['settingInstance'] }
            }
        }

        'ReusableSetting'
        {
            # A reusable settings group is one Settings Catalog setting instance (usually a group of child settings).
            ConvertTo-IntuneFlatSetting -InputObject $policy -OnlyKey 'description', 'settingDefinitionId'
            if ($policy['settingInstance']) { Get-IntuneSettingInstanceRow -Instance $policy['settingInstance'] }
        }

        'EnrollmentConfiguration'
        {
            $exclude = @('assignments', 'notificationTemplates')
            ConvertTo-IntuneFlatSetting -InputObject $policy -ExcludeKey $exclude | Where-Object { $_.Setting -notin 'displayName' }

            # Enrollment notifications keep their message text in separate template objects; they are saved beside the policy.
            foreach ($template in @($Item.Envelope['_notificationTemplates']))
            {
                if ($template -is [System.Collections.IDictionary])
                {
                    ConvertTo-IntuneFlatSetting -InputObject $template -Prefix ('messageTemplate[{0}]' -f $template['displayName']) -ExcludeKey 'displayName'
                }
            }
        }

        'AutopilotDevice'
        {
            # Only what an admin sets; enrollment state, last contact time and the like change on their own.
            ConvertTo-IntuneFlatSetting -InputObject $policy -OnlyKey 'groupTag', 'userPrincipalName', 'addressableUserName', 'displayName',
            'purchaseOrderIdentifier', 'manufacturer', 'model', 'productKey', 'systemFamily', 'skuNumber'
        }

        'EndpointSecurityIntent'
        {
            ConvertTo-IntuneFlatSetting -InputObject $policy -OnlyKey 'description', 'templateId', 'roleScopeTagIds'
            foreach ($setting in $policy['settings'])
            {
                $value = $setting['value']
                if ($null -eq $value -or ($value -is [string] -and $value -eq '')) { $value = $setting['valueJson'] }
                if ($value -is [System.Collections.IEnumerable] -and $value -isnot [string]) { $value = (@($value) -join ', ') }
                elseif ($value -is [IFormattable]) { $value = $value.ToString($null, $invariant) }
                [pscustomobject]@{ Setting = [string]$setting['definitionId']; Value = [string]$value }
            }
        }

        'GroupPolicyConfiguration'
        {
            ConvertTo-IntuneFlatSetting -InputObject $policy -OnlyKey 'description', 'roleScopeTagIds'
            foreach ($entry in $policy['definitionValues'])
            {
                $definition = $entry['definition']
                $label = '{0}: {1}\{2}' -f $definition['classType'], $definition['categoryPath'], $definition['displayName']
                $parts = @(foreach ($presentation in $entry['presentationValues'])
                    {
                        $value = $presentation['value']
                        if ($null -eq $value -and $presentation['values'])
                        {
                            $value = (@($presentation['values'] | ForEach-Object {
                                        if ($_ -is [System.Collections.IDictionary]) { '{0}={1}' -f $_['name'], $_['value'] } else { [string]$_ }
                                    }) -join ', ')
                        }
                        '{0}={1}' -f $presentation['presentation']['label'], $value
                    })
                $state = if ($entry['enabled'] -eq $true) { 'Enabled' } else { 'Disabled' }
                $text = if ($parts.Count -gt 0) { '{0} ({1})' -f $state, ($parts -join '; ') } else { $state }
                [pscustomobject]@{ Setting = $label; Value = $text }
            }
        }

        default
        {
            # Device configuration, compliance, remediation scripts, ADMX files, apps: every property is a setting.
            $exclude = @(
                'settings', 'assignments', 'definitionValues', 'relationships', 'largeIcon', 'settingCount', 'isAssigned',
                'uploadState', 'publishingState', 'dependentAppCount', 'supersedingAppCount', 'supersededAppCount',
                'committedContentVersion', 'uploadDateTime', 'status'
            )
            # The name is reported separately by the callers (and compared as its own difference).
            $nameKeys = @('displayName', 'name', 'fileName')
            ConvertTo-IntuneFlatSetting -InputObject $policy -ExcludeKey $exclude | Where-Object { $_.Setting -notin $nameKeys }
        }
    }
}
