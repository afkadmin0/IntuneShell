function Get-IntuneReusableSettingReference
{
    [CmdletBinding()]
    param([AllowNull()]$InputObject)

    if ($null -eq $InputObject -or $InputObject -is [string]) { return }

    if ($InputObject -is [System.Collections.IDictionary])
    {
        if ([string]$InputObject['@odata.type'] -like '*ReferenceSettingValue' -and $InputObject['value']) { $InputObject }
        foreach ($key in @($InputObject.Keys)) { Get-IntuneReusableSettingReference -InputObject $InputObject[$key] }
        return
    }

    if ($InputObject -is [System.Collections.IEnumerable])
    {
        foreach ($element in $InputObject) { Get-IntuneReusableSettingReference -InputObject $element }
    }
}
