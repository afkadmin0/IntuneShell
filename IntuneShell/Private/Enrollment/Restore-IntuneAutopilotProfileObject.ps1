function Restore-IntuneAutopilotProfileObject
{
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Item,
        [Parameter(Mandatory)][string]$Name,
        [switch]$SkipAssignments
    )

    $body = ConvertTo-IntuneGraphObject -InputObject $Item.Policy
    Remove-IntuneProperty -InputObject $body -Name 'id', 'createdDateTime', 'lastModifiedDateTime', 'assignments', 'assignedDevices'
    $body['displayName'] = $Name

    $created = Invoke-IntuneGraphRequest -Method POST -Path 'deviceManagement/windowsAutopilotDeploymentProfiles' -Body $body
    $newId = [string]$created['id']

    if (-not $SkipAssignments)
    {
        # Autopilot profiles have no /assign action for groups; every assignment is its own POST.
        Set-IntuneObjectAssignment -AssignPath "deviceManagement/windowsAutopilotDeploymentProfiles/$newId/assignments" -OneByOne `
            -Name $Name -Assignment $Item.Assignments -GroupMap $Item.AssignmentGroups
    }

    $newId
}
