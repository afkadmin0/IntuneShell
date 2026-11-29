function Get-IntuneEnrollmentConfigurationCategory
{
    [CmdletBinding()]
    param([AllowNull()][AllowEmptyString()][string]$ODataType)

    $known = @{
        windows10EnrollmentCompletionPageConfiguration       = 'EnrollmentStatusPage'
        deviceEnrollmentPlatformRestrictionsConfiguration    = 'PlatformRestrictions'
        deviceEnrollmentPlatformRestrictionConfiguration     = 'PlatformRestrictions'
        deviceEnrollmentLimitConfiguration                   = 'DeviceLimits'
        deviceEnrollmentWindowsHelloForBusinessConfiguration = 'WindowsHelloForBusiness'
        deviceEnrollmentNotificationConfiguration            = 'EnrollmentNotifications'
        windowsRestoreDeviceEnrollmentConfiguration          = 'WindowsRestore'
        deviceComanagementAuthorityConfiguration             = 'CoManagementAuthority'
    }

    $type = ([string]$ODataType) -replace '^#microsoft\.graph\.', ''
    if (-not $type) { return 'Other' }
    if ($known.ContainsKey($type)) { return $known[$type] }

    $name = $type -replace 'Configuration$', ''
    if (-not $name) { return 'Other' }
    $name.Substring(0, 1).ToUpperInvariant() + $name.Substring(1)
}
