function Restore-IntuneSettingsCatalogPolicy
{
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Item,
        [Parameter(Mandatory)][string]$Name,
        [switch]$SkipAssignments,

        # Backup location and a cache shared by the whole restore; used to re-point references to reusable settings.
        [string]$BackupPath,
        [hashtable]$ReferenceCache
    )

    $body = ConvertTo-IntuneGraphObject -InputObject $Item.Policy
    Remove-IntuneProperty -InputObject $body -Name 'id', 'createdDateTime', 'lastModifiedDateTime', 'settingCount', 'creationSource', 'isAssigned', 'version'
    $body['name'] = $Name

    # A restored reusable setting has a new ID: point the policy at the setting with the same name in this tenant.
    $references = @(Get-IntuneReusableSettingReference -InputObject $body)
    if ($references.Count -gt 0 -and $BackupPath)
    {
        if (-not $ReferenceCache) { $ReferenceCache = @{} }
        $ids = $null
        try
        {
            $ids = Get-IntuneReferenceIdMap -BackupPath $BackupPath -BackupType 'ReusableSetting' -CollectionPath 'deviceManagement/reusablePolicySettings' `
                -NameProperty 'displayName' -Cache $ReferenceCache
        }
        catch { Write-Verbose "Could not look up reusable settings: $($_.Exception.Message)" }

        foreach ($reference in $references)
        {
            $old = [string]$reference['value']
            if ($ids -and $ids.Remap.ContainsKey($old)) { $reference['value'] = $ids.Remap[$old] }
            elseif ($ids -and -not $ids.Present.Contains($old))
            {
                Write-Warning "'$Name' uses reusable setting $old, which does not exist in this tenant. Restore the reusable settings first with Restore-IntuneBackupReusableSetting."
            }
        }
    }

    $created = Invoke-IntuneGraphRequest -Method POST -Path 'deviceManagement/configurationPolicies' -Body $body
    $newId = [string]$created['id']

    if (-not $SkipAssignments)
    {
        Set-IntuneObjectAssignment -AssignPath "deviceManagement/configurationPolicies/$newId/assign" -BodyProperty 'assignments' `
            -Name $Name -Assignment $Item.Assignments -GroupMap $Item.AssignmentGroups
    }

    $newId
}
