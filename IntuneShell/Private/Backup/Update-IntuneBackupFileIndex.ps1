function Update-IntuneBackupFileIndex
{
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Root,

        # Step name -> full paths of the files this run wrote. Contains every step that ran.
        [Parameter(Mandatory)][System.Collections.IDictionary]$Written,

        # Steps that ran without errors and without a name filter.
        [string[]]$CompleteStep = @(),

        [AllowNull()][AllowEmptyString()][string]$TenantId,

        [switch]$RemoveDeleted
    )

    $separator = [System.IO.Path]::DirectorySeparatorChar
    $prefix = [System.IO.Path]::GetFullPath("$Root$separator").TrimEnd('\', '/') + $separator
    $writtenNow = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $index = @{}

    foreach ($step in @($Written.get_Keys()))
    {
        $index[$step] = New-Object System.Collections.Generic.List[string]
        foreach ($file in @($Written[$step]))
        {
            $relative = [System.IO.Path]::GetFullPath($file).Substring($prefix.Length).Replace('\', '/')
            $index[$step].Add($relative)
            [void]$writtenNow.Add($relative)
        }
    }

    $previous = $null
    $manifestPath = "${prefix}manifest.json"
    if (Test-Path -LiteralPath $manifestPath -PathType Leaf)
    {
        try { $previous = [System.IO.File]::ReadAllText($manifestPath) | ConvertFrom-Json }
        catch { Write-Warning "The previous manifest.json could not be read: $($_.Exception.Message)" }
    }

    $remove = [bool]$RemoveDeleted
    if ($remove -and $previous)
    {
        if ($previous.PSObject.Properties.Name -notcontains 'files')
        {
            Write-Warning 'The previous manifest.json has no file list (made by an older version), so -RemoveDeleted removed nothing.'
        }
        elseif ($previous.tenantId -and $TenantId -and $previous.tenantId -ne $TenantId)
        {
            Write-Warning "The previous backup in '$Root' belongs to another tenant ($($previous.tenantId)), so -RemoveDeleted removed nothing."
            $remove = $false
        }
    }

    $removed = New-Object System.Collections.Generic.List[string]
    $kept = New-Object System.Collections.Generic.List[string]

    if ($previous -and $previous.files)
    {
        foreach ($property in $previous.files.PSObject.Properties)
        {
            $step = $property.Name
            foreach ($relative in @($property.Value))
            {
                if (-not $relative -or $writtenNow.Contains($relative)) { continue }

                # Never follow an entry that points outside the backup folder.
                $full = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($prefix, $relative))
                if (-not $full.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) { continue }
                if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }

                if ($remove -and $CompleteStep -contains $step)
                {
                    Remove-Item -LiteralPath $full -Force
                    Write-Verbose "Removed '$relative'."
                    $removed.Add($relative)

                    $parent = Split-Path -Parent $full
                    while ($parent.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase) -and @(Get-ChildItem -LiteralPath $parent -Force).Count -eq 0)
                    {
                        Remove-Item -LiteralPath $parent -Force
                        $parent = Split-Path -Parent $parent
                    }
                    continue
                }

                if (-not $index.ContainsKey($step)) { $index[$step] = New-Object System.Collections.Generic.List[string] }
                $index[$step].Add($relative)
                if ($remove -and $Written.Contains($step) -and $kept -notcontains $step) { $kept.Add($step) }
            }
        }
    }

    if ($kept.Count -gt 0)
    {
        Write-Warning "-RemoveDeleted kept earlier files of these steps because they had errors or were filtered by name: $($kept -join ', ')."
    }

    $files = [ordered]@{}
    $steps = [string[]]@($index.get_Keys())
    [Array]::Sort($steps, [System.StringComparer]::Ordinal)
    foreach ($step in $steps)
    {
        if ($index[$step].Count -eq 0) { continue }
        $paths = $index[$step].ToArray()
        [Array]::Sort($paths, [System.StringComparer]::Ordinal)
        $files[$step] = $paths
    }

    [pscustomobject]@{ Files = $files; Removed = $removed.ToArray() }
}
