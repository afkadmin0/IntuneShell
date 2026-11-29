function ConvertTo-IntuneFlatSetting
{
    [CmdletBinding()]
    param(
        [AllowNull()]$InputObject,
        [string]$Prefix = '',
        [string[]]$ExcludeKey = @(),
        [string[]]$OnlyKey
    )

    if ($null -eq $InputObject -or $InputObject -isnot [System.Collections.IDictionary]) { return }

    $skip = @('id', 'createdDateTime', 'lastModifiedDateTime', 'version') + $ExcludeKey
    $invariant = [System.Globalization.CultureInfo]::InvariantCulture

    foreach ($key in @($InputObject.Keys))
    {
        $name = [string]$key
        if ($name -in $skip -or $name -like '*@odata.context') { continue }
        if ($OnlyKey -and $name -notin $OnlyKey) { continue }

        $value = $InputObject[$key]
        if ($null -eq $value) { continue }
        $path = if ($Prefix) { '{0}.{1}' -f $Prefix, $name } else { $name }

        if ($value -is [System.Collections.IDictionary])
        {
            ConvertTo-IntuneFlatSetting -InputObject $value -Prefix $path -ExcludeKey $ExcludeKey
            continue
        }

        if ($value -is [System.Collections.IEnumerable] -and $value -isnot [string])
        {
            $items = @($value)
            if ($items.Count -eq 0) { continue }

            $complex = @($items | Where-Object { $_ -is [System.Collections.IDictionary] -or ($_ -is [System.Collections.IEnumerable] -and $_ -isnot [string]) })
            if ($complex.Count -eq 0)
            {
                $text = (@($items | ForEach-Object { if ($_ -is [IFormattable]) { $_.ToString($null, $invariant) } else { [string]$_ } }) -join ', ')
                [pscustomobject]@{ Setting = $path; Value = $text }
                continue
            }

            # Label array elements by a stable identity when there is one, otherwise by position.
            $labels = @(foreach ($item in $items)
                {
                    $label = $null
                    if ($item -is [System.Collections.IDictionary])
                    {
                        foreach ($candidate in 'omaUri', 'settingDefinitionId', 'definitionId', 'displayName', 'name')
                        {
                            if ($item[$candidate]) { $label = [string]$item[$candidate]; break }
                        }
                    }
                    [string]$label
                })
            $useLabels = (@($labels | Where-Object { $_ }).Count -eq $items.Count) -and (@($labels | Select-Object -Unique).Count -eq $items.Count)

            for ($i = 0; $i -lt $items.Count; $i++)
            {
                $segment = if ($useLabels) { '{0}[{1}]' -f $path, $labels[$i] } else { '{0}[{1}]' -f $path, $i }
                ConvertTo-IntuneFlatSetting -InputObject $items[$i] -Prefix $segment -ExcludeKey $ExcludeKey
            }
            continue
        }

        if ($value -is [string])
        {
            if ($value -eq '') { continue }
            if ($name -in 'detectionScriptContent', 'remediationScriptContent')
            {
                try { $value = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($value)).TrimStart([char]0xFEFF) }
                catch { Write-Verbose "Script content of '$path' is not base64." }
            }
            elseif ($name -eq 'content')
            {
                try
                {
                    $bytes = [Convert]::FromBase64String($value)
                    $sha = [System.Security.Cryptography.SHA256]::Create()
                    $hash = ([BitConverter]::ToString($sha.ComputeHash($bytes)) -replace '-', '').ToLowerInvariant()
                    $value = 'sha256:{0} ({1} bytes)' -f $hash, $bytes.Length
                }
                catch { Write-Verbose "Content of '$path' is not base64." }
            }
            [pscustomobject]@{ Setting = $path; Value = $value }
            continue
        }

        $text = if ($value -is [IFormattable]) { $value.ToString($null, $invariant) } else { [string]$value }
        [pscustomobject]@{ Setting = $path; Value = $text }
    }
}
