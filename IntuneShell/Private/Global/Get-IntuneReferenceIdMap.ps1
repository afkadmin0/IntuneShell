function Get-IntuneReferenceIdMap
{
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$BackupPath,
        [Parameter(Mandatory)][string]$BackupType,
        [Parameter(Mandatory)][string]$CollectionPath,
        [Parameter(Mandatory)][string]$NameProperty,
        [hashtable]$Cache
    )

    $key = '{0}|{1}' -f $BackupPath, $BackupType
    if ($Cache -and $Cache.ContainsKey($key)) { return $Cache[$key] }

    $existing = Get-IntuneExistingObjectMap -CollectionPath $CollectionPath -NameProperty $NameProperty

    $present = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($ids in $existing.Values) { foreach ($id in $ids) { [void]$present.Add([string]$id) } }

    $remap = @{}
    $items = @()
    try { $items = @(Import-IntuneBackupItem -Path $BackupPath -Type $BackupType) }
    catch { Write-Verbose "Could not read $BackupType items from '$BackupPath': $($_.Exception.Message)" }

    foreach ($item in $items)
    {
        if (-not $item.SourceId -or $present.Contains([string]$item.SourceId)) { continue }
        if ($existing.ContainsKey([string]$item.Name)) { $remap[[string]$item.SourceId] = [string]@($existing[[string]$item.Name])[0] }
    }

    $result = [pscustomobject]@{ Present = $present; Remap = $remap }
    if ($Cache) { $Cache[$key] = $result }
    $result
}
