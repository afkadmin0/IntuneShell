function Export-IntuneAppleEnrollmentBackup
{
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [ValidateSet('All', 'AutomatedDeviceEnrollment', 'UserInitiated')]
        [string]$Scope = 'All',
        [switch]$SkipAssignments
    )

    $base = Join-Path (Join-Path $Path 'Enrollment') 'Apple'

    if ($Scope -in 'All', 'AutomatedDeviceEnrollment')
    {
        $platforms = @{ ios = 'iOS'; macos = 'macOS'; visionos = 'visionOS'; tvos = 'tvOS' }

        foreach ($token in @(Invoke-IntuneGraphPaged -Beta -Path 'deviceManagement/depOnboardingSettings' | Get-IntuneStableOrder))
        {
            $tokenId = [string]$token['id']
            $tokenName = [string]$token['tokenName']
            if (-not $tokenName) { $tokenName = [string]$token['appleIdentifier'] }

            $tokenInfo = [ordered]@{}
            foreach ($key in 'id', 'tokenName', 'appleIdentifier', 'tokenType', 'tokenExpirationDateTime')
            {
                if ($token.Contains($key)) { $tokenInfo[$key] = ConvertTo-IntuneGraphObject -InputObject $token[$key] }
            }

            try
            {
                $enrollmentProfiles = @(Invoke-IntuneGraphPaged -Beta -Path "deviceManagement/depOnboardingSettings/$tokenId/enrollmentProfiles" | Get-IntuneStableOrder)
            }
            catch
            {
                Write-Warning "Failed to read the enrollment profiles of Apple token '$tokenName': $($_.Exception.Message)"
                New-IntuneOperationResult -Type 'AppleEnrollmentProfile' -Name "Token '$tokenName'" -SourceId $tokenId -Status 'Failed' -Message $_.Exception.Message
                continue
            }

            foreach ($enrollmentProfile in $enrollmentProfiles)
            {
                $name = [string]$enrollmentProfile['displayName']
                $id = [string]$enrollmentProfile['id']

                # #microsoft.graph.depIOSEnrollmentProfile -> iOS, depMacOSEnrollmentProfile -> macOS, ...
                $platformKey = (([string]$enrollmentProfile['@odata.type']) -replace '^#microsoft\.graph\.dep', '' -replace 'EnrollmentProfile$', '').ToLowerInvariant()
                $category = if ($platforms.ContainsKey($platformKey)) { $platforms[$platformKey] } elseif ($platformKey) { $platformKey } else { 'Other' }

                try
                {
                    $object = ConvertTo-IntuneGraphObject -InputObject $enrollmentProfile
                    $directory = Join-Path (Join-Path $base 'AutomatedDeviceEnrollment') $category

                    $file = Export-IntuneBackupItem -Directory $directory -Type 'AppleEnrollmentProfile' -Category $category -Name $name -Object $object -Extra @{ _enrollmentProgramToken = $tokenInfo }
                    New-IntuneOperationResult -Type 'AppleEnrollmentProfile' -Category $category -Name $name -SourceId $id -Status 'Exported' -Path $file.FullName
                }
                catch
                {
                    Write-Warning "Failed to back up Apple enrollment profile '$name': $($_.Exception.Message)"
                    New-IntuneOperationResult -Type 'AppleEnrollmentProfile' -Category $category -Name $name -SourceId $id -Status 'Failed' -Message $_.Exception.Message
                }
            }
        }
    }

    if ($Scope -in 'All', 'UserInitiated')
    {
        $directory = Join-Path $base 'UserInitiatedEnrollment'

        foreach ($enrollmentProfile in @(Invoke-IntuneGraphPaged -Beta -Path 'deviceManagement/appleUserInitiatedEnrollmentProfiles' | Get-IntuneStableOrder))
        {
            $name = [string]$enrollmentProfile['displayName']
            $id = [string]$enrollmentProfile['id']

            try
            {
                $object = ConvertTo-IntuneGraphObject -InputObject $enrollmentProfile

                $assignments = @()
                if (-not $SkipAssignments)
                {
                    $assignments = @(Invoke-IntuneGraphPaged -Beta -Path "deviceManagement/appleUserInitiatedEnrollmentProfiles/$id/assignments")
                }

                $file = Export-IntuneBackupItem -Directory $directory -Type 'AppleUserInitiatedEnrollmentProfile' -Category 'UserInitiated' -Name $name -Object $object -Assignment $assignments
                New-IntuneOperationResult -Type 'AppleUserInitiatedEnrollmentProfile' -Category 'UserInitiated' -Name $name -SourceId $id -Status 'Exported' -Path $file.FullName
            }
            catch
            {
                Write-Warning "Failed to back up Apple user-initiated enrollment profile '$name': $($_.Exception.Message)"
                New-IntuneOperationResult -Type 'AppleUserInitiatedEnrollmentProfile' -Category 'UserInitiated' -Name $name -SourceId $id -Status 'Failed' -Message $_.Exception.Message
            }
        }
    }
}
