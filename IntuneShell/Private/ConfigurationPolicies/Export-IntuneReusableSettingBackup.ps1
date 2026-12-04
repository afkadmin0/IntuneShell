function Export-IntuneReusableSettingBackup
{
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path
    )

    $base = Join-Path (Join-Path $Path 'ConfigurationPolicies') 'ReusableSettings'

    foreach ($listed in @(Invoke-IntuneGraphPaged -Beta -Path 'deviceManagement/reusablePolicySettings' | Get-IntuneStableOrder))
    {
        $name = [string]$listed['displayName']
        $id = [string]$listed['id']
        $category = 'Other'

        try
        {
            $setting = $listed
            if (-not $setting['settingInstance']) { $setting = Invoke-IntuneGraphRequest -Path "deviceManagement/reusablePolicySettings/$id" }

            $referencing = @()
            if ([int]$setting['referencingConfigurationPolicyCount'] -gt 0)
            {
                # Ordered, because the first referencing policy with a template family decides the folder of the setting.
                try { $referencing = @(Invoke-IntuneGraphPaged -Beta -Path "deviceManagement/reusablePolicySettings/$id/referencingConfigurationPolicies" | Get-IntuneStableOrder) }
                catch { Write-Verbose "Could not list the policies that use reusable setting '$name': $($_.Exception.Message)" }
            }

            $category = Get-IntuneReusableSettingCategory -SettingDefinitionId ([string]$setting['settingDefinitionId']) -ReferencingPolicy $referencing

            $object = ConvertTo-IntuneGraphObject -InputObject $setting
            [void]$object.Remove('referencingConfigurationPolicies')

            $usedBy = @(foreach ($policy in $referencing) { [ordered]@{ id = [string]$policy['id']; name = [string]$policy['name'] } })

            $file = Export-IntuneBackupItem -Directory (Join-Path $base $category) -Type 'ReusableSetting' -Category $category -Name $name -Object $object -Extra @{ _referencingPolicies = $usedBy }
            New-IntuneOperationResult -Type 'ReusableSetting' -Category $category -Name $name -SourceId $id -Status 'Exported' -Path $file.FullName
        }
        catch
        {
            Write-Warning "Failed to back up reusable setting '$name': $($_.Exception.Message)"
            New-IntuneOperationResult -Type 'ReusableSetting' -Category $category -Name $name -SourceId $id -Status 'Failed' -Message $_.Exception.Message
        }
    }
}
