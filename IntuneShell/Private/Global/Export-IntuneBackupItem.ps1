function Export-IntuneBackupItem
{
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Directory,
        [Parameter(Mandatory)][string]$Type,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Name,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Object,
        [object[]]$Assignment = @(),
        [System.Collections.IDictionary]$Extra,
        [string]$Category
    )

    $run = $script:IntuneBackupRun
    $noTimestamps = [bool]($run -and $run.NoTimestamps)

    $policy = ConvertTo-IntuneCanonicalObject -InputObject (ConvertTo-IntuneGraphObject -InputObject $Object) -NoTimestamps:$noTimestamps
    $assignments = ConvertTo-IntuneCanonicalObject -InputObject (ConvertTo-IntuneGraphObject -InputObject $Assignment) -PropertyName 'assignments' -NoTimestamps:$noTimestamps

    $groups = [ordered]@{}
    foreach ($entry in $assignments)
    {
        $target = $entry['target']
        $groupId = if ($target) { $target['groupId'] } else { $null }
        if ($groupId -and -not $groups.Contains($groupId))
        {
            $groups[$groupId] = Get-IntuneGroupDisplayName -Id $groupId
        }
    }

    $module = $MyInvocation.MyCommand.Module
    $context = Get-MgContext -ErrorAction SilentlyContinue
    $sourceId = [string]$policy['id']

    $meta = [ordered]@{
        type     = $Type
        category = $Category
        name     = $Name
        sourceId = $sourceId
        tenantId = $context.TenantId
    }
    if (-not $noTimestamps) { $meta['backedUpAt'] = (Get-Date).ToUniversalTime().ToString('o') }
    $meta['moduleVersion'] = if ($module) { $module.Version.ToString() } else { 'unknown' }

    $envelope = [ordered]@{
        _backupMeta       = $meta
        _assignmentGroups = ConvertTo-IntuneCanonicalObject -InputObject $groups
        assignments       = $assignments
    }

    if ($Extra)
    {
        $extraKeys = [string[]]@($Extra.get_Keys())
        [Array]::Sort($extraKeys, [System.StringComparer]::Ordinal)
        foreach ($key in $extraKeys)
        {
            $envelope[$key] = ConvertTo-IntuneCanonicalObject -InputObject (ConvertTo-IntuneGraphObject -InputObject $Extra[$key]) -PropertyName $key -NoTimestamps:$noTimestamps
        }
    }
    $envelope['policy'] = $policy

    [void][System.IO.Directory]::CreateDirectory($Directory)

    # During a backup only a file written by this run is a name clash; one left by an earlier export (-Force) is replaced.
    $isTaken = { param($candidate) if ($run) { $run.Files.Contains($candidate) } else { Test-Path -LiteralPath $candidate } }

    $baseName = ConvertTo-IntuneSafeFileName -Name $Name
    $file = Join-Path $Directory "$baseName.json"
    if (& $isTaken $file)
    {
        $short = if ($sourceId.Length -ge 8) { $sourceId.Substring(0, 8) } elseif ($sourceId) { $sourceId } else { 'copy' }
        $file = Join-Path $Directory "$baseName ($short).json"
        for ($number = 2; (& $isTaken $file); $number++) { $file = Join-Path $Directory "$baseName ($short) $number.json" }
    }

    $json = (ConvertTo-IntuneJson -InputObject $envelope) + "`n"
    [System.IO.File]::WriteAllText($file, $json, (New-Object System.Text.UTF8Encoding($false)))
    Register-IntuneBackupFile -Path $file

    Get-Item -LiteralPath $file
}
