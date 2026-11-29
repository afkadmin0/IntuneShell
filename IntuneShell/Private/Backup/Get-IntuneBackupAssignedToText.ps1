function Get-IntuneBackupAssignedToText
{
    [CmdletBinding()]
    param([AllowNull()][object[]]$Assignment)

    $rows = @($Assignment | Where-Object { $_ })
    if ($rows.Count -eq 0) { return 'Not assigned' }

    (@($rows | ForEach-Object { if ($_.Mode -eq 'Exclude') { '{0} [exclude]' -f $_.Target } else { $_.Target } }) -join ', ')
}
