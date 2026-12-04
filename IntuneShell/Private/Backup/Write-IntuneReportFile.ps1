function Write-IntuneReportFile
{
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][object[]]$Section,
        [switch]$Force,
        [switch]$NoTimestamps
    )

    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $extension = [System.IO.Path]::GetExtension($full).ToLowerInvariant()
    if ($extension -notin '.html', '.htm', '.md', '.csv', '.json')
    {
        throw "Unsupported report format '$extension'. Use a .html, .md, .csv or .json file name."
    }
    if ((Test-Path -LiteralPath $full) -and -not $Force) { throw "'$full' already exists. Choose another path or use -Force." }

    $directory = Split-Path -Parent $full
    if ($directory) { [void][System.IO.Directory]::CreateDirectory($directory) }

    $limit = 1000
    $cell = {
        param($value)
        $text = [string]$value
        if ($text.Length -gt $limit) { $text = $text.Substring(0, $limit) + '...' }
        $text
    }
    $columnsOf = {
        param($rows)
        $names = New-Object System.Collections.Generic.List[string]
        foreach ($row in $rows) { foreach ($property in $row.PSObject.Properties) { if (-not $names.Contains($property.Name)) { $names.Add($property.Name) } } }
        , $names.ToArray()
    }

    $generated = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    $encode = { param($s) [System.Net.WebUtility]::HtmlEncode([string]$s) }

    if ($extension -in '.html', '.htm')
    {
        $html = New-Object System.Text.StringBuilder
        [void]$html.AppendLine('<!doctype html><html lang="en"><head><meta charset="utf-8">')
        [void]$html.AppendLine('<title>' + (& $encode $Title) + '</title>')
        [void]$html.AppendLine('<style>body{font-family:Segoe UI,Arial,sans-serif;margin:24px;color:#1f2328}h1{margin-bottom:4px}h2{margin-top:32px;border-bottom:1px solid #d0d7de;padding-bottom:4px}.note{color:#57606a;margin:4px 0 8px}table{border-collapse:collapse;width:100%;font-size:13px}th,td{border:1px solid #d0d7de;padding:4px 8px;text-align:left;vertical-align:top;white-space:pre-wrap;word-break:break-word}th{background:#f6f8fa}.Added td{background:#e6ffec}.Removed td{background:#ffebe9}.Modified td{background:#fff8c5}</style></head><body>')
        $stamp = if ($NoTimestamps) { '' } else { '<div class="note">Generated ' + $generated + '</div>' }
        [void]$html.AppendLine('<h1>' + (& $encode $Title) + '</h1>' + $stamp)

        foreach ($entry in $Section)
        {
            $rows = @($entry.Rows | Where-Object { $null -ne $_ })
            [void]$html.AppendLine('<h2>' + (& $encode $entry.Heading) + '</h2>')
            if ($entry.Note) { [void]$html.AppendLine('<div class="note">' + (& $encode $entry.Note) + '</div>') }
            if ($rows.Count -eq 0) { [void]$html.AppendLine('<p>None.</p>'); continue }

            $columns = & $columnsOf $rows
            [void]$html.AppendLine('<table><thead><tr>' + (($columns | ForEach-Object { '<th>' + (& $encode $_) + '</th>' }) -join '') + '</tr></thead><tbody>')
            foreach ($row in $rows)
            {
                $class = if ($row.PSObject.Properties['Change']) { ' class="{0}"' -f (& $encode $row.Change) } else { '' }
                $cells = ($columns | ForEach-Object { '<td>' + (& $encode (& $cell $row.$_)) + '</td>' }) -join ''
                [void]$html.AppendLine('<tr' + $class + '>' + $cells + '</tr>')
            }
            [void]$html.AppendLine('</tbody></table>')
        }
        [void]$html.AppendLine('</body></html>')
        $content = $html.ToString()
    }
    elseif ($extension -eq '.md')
    {
        $markdown = New-Object System.Text.StringBuilder
        [void]$markdown.AppendLine('# ' + $Title)
        if (-not $NoTimestamps)
        {
            [void]$markdown.AppendLine('')
            [void]$markdown.AppendLine('Generated ' + $generated)
        }
        foreach ($entry in $Section)
        {
            $rows = @($entry.Rows | Where-Object { $null -ne $_ })
            [void]$markdown.AppendLine('')
            [void]$markdown.AppendLine('## ' + $entry.Heading)
            [void]$markdown.AppendLine('')
            if ($entry.Note) { [void]$markdown.AppendLine($entry.Note); [void]$markdown.AppendLine('') }
            if ($rows.Count -eq 0) { [void]$markdown.AppendLine('None.'); continue }

            $columns = & $columnsOf $rows
            [void]$markdown.AppendLine('| ' + ($columns -join ' | ') + ' |')
            [void]$markdown.AppendLine('|' + (($columns | ForEach-Object { ' --- |' }) -join ''))
            foreach ($row in $rows)
            {
                $cells = $columns | ForEach-Object { ((& $cell $row.$_) -replace '\|', '\|' -replace '\r?\n', ' ') }
                [void]$markdown.AppendLine('| ' + ($cells -join ' | ') + ' |')
            }
        }
        $content = $markdown.ToString()
    }
    elseif ($extension -eq '.json')
    {
        $data = [ordered]@{ title = $Title }
        if (-not $NoTimestamps) { $data['generated'] = $generated }
        $data['sections'] = @($Section | ForEach-Object { [ordered]@{ heading = $_.Heading; note = $_.Note; rows = @($_.Rows | Where-Object { $null -ne $_ }) } })
        $content = ConvertTo-IntuneJson -InputObject (ConvertTo-IntuneGraphObject -InputObject $data)
    }
    else
    {
        # CSV: one table, so every row gets a Section column and the union of all columns.
        $all = New-Object System.Collections.Generic.List[object]
        foreach ($entry in $Section)
        {
            foreach ($row in @($entry.Rows | Where-Object { $null -ne $_ }))
            {
                $copy = [ordered]@{ Section = $entry.Heading }
                foreach ($property in $row.PSObject.Properties) { $copy[$property.Name] = $property.Value }
                $all.Add([pscustomobject]$copy)
            }
        }
        $columns = & $columnsOf $all.ToArray()
        $content = (@($all | Select-Object -Property $columns | ConvertTo-Csv -NoTypeInformation) -join [Environment]::NewLine)
    }

    [System.IO.File]::WriteAllText($full, $content, (New-Object System.Text.UTF8Encoding($false)))
    Get-Item -LiteralPath $full
}
