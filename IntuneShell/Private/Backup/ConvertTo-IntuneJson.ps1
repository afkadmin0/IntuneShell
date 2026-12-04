function ConvertTo-IntuneJson
{
    param($InputObject, [string]$Indent = '')

    $special = '[\x00-\x1f"\\]'

    if ($InputObject -is [string] -or $InputObject -is [char])
    {
        $text = ([string]$InputObject).Replace('\', '\\').Replace('"', '\"').Replace("`r", '\r').Replace("`n", '\n').Replace("`t", '\t')
        if ($text -match '[\x00-\x1f]')
        {
            $text = [regex]::Replace($text, '[\x00-\x1f]', [System.Text.RegularExpressions.MatchEvaluator] { param($match) '\u{0:x4}' -f [int][char]$match.Value })
        }
        return '"' + $text + '"'
    }

    if ($null -eq $InputObject) { return 'null' }
    if ($InputObject -is [bool]) { if ($InputObject) { return 'true' } else { return 'false' } }

    $inner = "$Indent  "

    if ($InputObject -is [System.Collections.IDictionary])
    {
        if ($InputObject.get_Count() -eq 0) { return '{}' }
        $members = foreach ($key in $InputObject.get_Keys())
        {
            $name = [string]$key
            $name = if ($name -notmatch $special) { "`"$name`"" } else { ConvertTo-IntuneJson $name }
            $value = $InputObject[$key]
            $text = if ($value -is [string] -and $value -notmatch $special) { "`"$value`"" } else { ConvertTo-IntuneJson $value $inner }
            "$inner${name}: $text"
        }
        return "{`n" + ($members -join ",`n") + "`n$Indent}"
    }

    if ($InputObject -is [System.Collections.IEnumerable])
    {
        $elements = @(foreach ($element in $InputObject)
            {
                $text = if ($element -is [string] -and $element -notmatch $special) { "`"$element`"" } else { ConvertTo-IntuneJson $element $inner }
                "$inner$text"
            })
        if ($elements.Count -eq 0) { return '[]' }
        return "[`n" + ($elements -join ",`n") + "`n$Indent]"
    }

    $typeCode = [int][System.Type]::GetTypeCode($InputObject.GetType())
    if ($InputObject -isnot [enum] -and $typeCode -ge [int][System.TypeCode]::SByte -and $typeCode -le [int][System.TypeCode]::Decimal)
    {
        $invariant = [System.Globalization.CultureInfo]::InvariantCulture
        if ($InputObject -is [double] -or $InputObject -is [single]) { return $InputObject.ToString('R', $invariant) }
        return $InputObject.ToString($invariant)
    }

    ConvertTo-IntuneJson ([string]$InputObject)
}
