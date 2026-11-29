function Get-IntuneSettingInstanceRow
{
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Instance,
        [string]$Parent = ''
    )

    $definitionId = [string]$Instance['settingDefinitionId']
    $path = if ($Parent) { '{0} / {1}' -f $Parent, $definitionId } else { $definitionId }
    $type = [string]$Instance['@odata.type']
    $invariant = [System.Globalization.CultureInfo]::InvariantCulture

    # Choice values are "<settingDefinitionId>_<option>"; show just the option.
    $choice = {
        param($v)
        $text = [string]$v
        if ($text.StartsWith($definitionId + '_')) { $text.Substring($definitionId.Length + 1) } else { $text }
    }
    $simple = { param($v) if ($v -is [IFormattable]) { $v.ToString($null, $invariant) } else { [string]$v } }

    if ($type -like '*GroupSettingCollectionInstance')
    {
        $index = 0
        foreach ($group in $Instance['groupSettingCollectionValue'])
        {
            foreach ($child in $group['children']) { Get-IntuneSettingInstanceRow -Instance $child -Parent ('{0}[{1}]' -f $path, $index) }
            $index++
        }
        return
    }

    if ($type -like '*GroupSettingInstance')
    {
        foreach ($child in $Instance['groupSettingValue']['children']) { Get-IntuneSettingInstanceRow -Instance $child -Parent $path }
        return
    }

    $children = @()
    if ($type -like '*ChoiceSettingCollectionInstance')
    {
        $values = @()
        foreach ($entry in $Instance['choiceSettingCollectionValue'])
        {
            $values += & $choice $entry['value']
            $children += @($entry['children'])
        }
    }
    elseif ($type -like '*ChoiceSettingInstance')
    {
        $entry = $Instance['choiceSettingValue']
        $values = @(& $choice $entry['value'])
        $children = @($entry['children'])
    }
    elseif ($type -like '*SimpleSettingCollectionInstance')
    {
        $values = @()
        foreach ($entry in $Instance['simpleSettingCollectionValue']) { $values += & $simple $entry['value'] }
    }
    elseif ($type -like '*SimpleSettingInstance')
    {
        $values = @(& $simple $Instance['simpleSettingValue']['value'])
    }
    else
    {
        $values = @('({0})' -f ($type -replace '^#microsoft\.graph\.', ''))
    }

    [pscustomobject]@{ Setting = $path; Value = ($values -join ', ') }

    foreach ($child in $children)
    {
        if ($null -ne $child) { Get-IntuneSettingInstanceRow -Instance $child -Parent $path }
    }
}
