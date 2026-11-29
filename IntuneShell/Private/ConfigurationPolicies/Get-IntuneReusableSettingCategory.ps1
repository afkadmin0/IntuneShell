function Get-IntuneReusableSettingCategory
{
    [CmdletBinding()]
    param(
        [AllowNull()][AllowEmptyString()][string]$SettingDefinitionId,
        [AllowNull()][object[]]$ReferencingPolicy = @()
    )

    foreach ($policy in @($ReferencingPolicy))
    {
        if ($null -eq $policy) { continue }

        $template = $policy['templateReference']
        $family = if ($template) { [string]$template['templateFamily'] } else { '' }
        if ($family -and $family -ne 'none')
        {
            return (Get-IntuneConfigurationPolicyCategory -TemplateFamily $family).Category
        }
    }

    $definition = ([string]$SettingDefinitionId).ToLowerInvariant()
    if ($definition -like '*firewall*') { return 'Firewall' }
    if ($definition -like '*privilegemanagement*' -or $definition -like '*elevation*') { return 'EndpointPrivilegeManagement' }
    if ($definition -like '*devicecontrol*' -or $definition -like '*removablestorage*' -or $definition -like '*printer*') { return 'AttackSurfaceReduction' }

    'Other'
}
