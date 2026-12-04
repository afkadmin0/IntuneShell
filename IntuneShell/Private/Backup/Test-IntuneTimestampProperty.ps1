function Test-IntuneTimestampProperty
{
    [CmdletBinding()]
    param([AllowNull()][AllowEmptyString()][string]$Name)

    $Name -match '^(last\w*|creation|created|modified|updated|deleted|upload|uploaded|release|tokenCreation|tokenExpiration|deploymentProfileAssigned)DateTime$'
}
