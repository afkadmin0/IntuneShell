function Register-IntuneBackupFile
{
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    $run = $script:IntuneBackupRun
    if (-not $run) { return }
    if ($run.Files.Add($Path)) { $run.StepFiles.Add($Path) }
}
