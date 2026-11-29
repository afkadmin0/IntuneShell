function Compare-IntuneBackupRowSet
{
    [CmdletBinding()]
    param(
        [AllowNull()][object[]]$Reference,
        [AllowNull()][object[]]$Difference,
        [string]$KeyProperty = 'Key',
        [string]$LabelProperty = 'Label',
        [string]$ValueProperty = 'Value'
    )

    $build = {
        param($rows)
        $map = [ordered]@{}
        foreach ($row in @($rows | Where-Object { $null -ne $_ }))
        {
            $base = ([string]$row.$KeyProperty).ToLowerInvariant()
            $key = $base
            $n = 2
            while ($map.Contains($key)) { $key = '{0} #{1}' -f $base, $n; $n++ }
            $map[$key] = $row
        }
        $map
    }

    $left = & $build $Reference
    $right = & $build $Difference

    foreach ($key in $left.Keys)
    {
        $row = $left[$key]
        if (-not $right.Contains($key))
        {
            [pscustomobject]@{ Change = 'Removed'; Item = [string]$row.$LabelProperty; Reference = [string]$row.$ValueProperty; Difference = '' }
        }
        elseif ([string]$row.$ValueProperty -cne [string]$right[$key].$ValueProperty)
        {
            [pscustomobject]@{ Change = 'Modified'; Item = [string]$row.$LabelProperty; Reference = [string]$row.$ValueProperty; Difference = [string]$right[$key].$ValueProperty }
        }
    }
    foreach ($key in $right.Keys)
    {
        if (-not $left.Contains($key))
        {
            $row = $right[$key]
            [pscustomobject]@{ Change = 'Added'; Item = [string]$row.$LabelProperty; Reference = ''; Difference = [string]$row.$ValueProperty }
        }
    }
}
