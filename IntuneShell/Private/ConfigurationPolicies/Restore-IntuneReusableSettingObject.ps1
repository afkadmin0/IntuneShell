function Restore-IntuneReusableSettingObject
{
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Item,
        [Parameter(Mandatory)][string]$Name
    )

    $body = ConvertTo-IntuneGraphObject -InputObject $Item.Policy
    Remove-IntuneProperty -InputObject $body -Name 'id', 'createdDateTime', 'lastModifiedDateTime', 'version',
    'referencingConfigurationPolicyCount', 'referencingConfigurationPolicies'
    $body['displayName'] = $Name

    $created = Invoke-IntuneGraphRequest -Method POST -Path 'deviceManagement/reusablePolicySettings' -Body $body
    [string]$created['id']
}
