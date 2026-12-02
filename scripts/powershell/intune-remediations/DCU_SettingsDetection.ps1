# Update Schedule
$SchedulePath = "HKLM:\SOFTWARE\DELL\UpdateService\Clients\CommandUpdate\Preferences\Settings\Schedule"
$ScheduleKeys = @{
    "AutomationMode" = "ScanDownloadApplyNotify"
    "DayOfWeek" = "Thursday"
    "DeferRestartCount" = "2"
    "DeferRestartInterval" = "4"
    "MonthlyScheduleMode" = "WeekDayOfMonth"
    "ScheduleMode" = "Monthly"
    "SystemRestartDeferral" = "1"
    "WeekOfMonth" = "last"
}

# DCU Configuration
$CfgPath = "HKLM:\SOFTWARE\DELL\UpdateService\Clients\CommandUpdate\Preferences\Cfg"
$CfgKeys = @{
    "LockSettings" = 1
    "ShowSetupPopup" = 0
}

# Update Severity Options (Security, Critical, Recommended, Optional)
$RecommendedLevelPath = "HKLM:\SOFTWARE\DELL\UpdateService\Clients\CommandUpdate\Preferences\Settings\UpdateFilter\RecommendedLevel"
$RecommendedLevelKeys = @{
    "IsOptionalUpdatesSelected" = 0
}

# Update Type Options (BIOS, Firmware, Driver, Application, Others)
$UpdateTypePath = "HKLM:\SOFTWARE\DELL\UpdateService\Clients\CommandUpdate\Preferences\Settings\UpdateFilter\UpdateType"
$UpdateTypeKeys = @{
    "IsApplicationSelected" = 0
    "IsUpdateTypeOtherSelected" = 0
    "IsUtilitySelected" = 0
}

# Combine all paths and keys
$PathsAndKeys = @{
    $SchedulePath = $ScheduleKeys
    $CfgPath = $CfgKeys
    $RecommendedLevelPath = $RecommendedLevelKeys
    $UpdateTypePath = $UpdateTypeKeys
}

$nonCompliantKeys = @()

# Check each path and key for compliance
foreach ($path in $PathsAndKeys.Keys) {
    foreach ($key in $PathsAndKeys[$path].Keys) {
        $value = Get-ItemPropertyValue -Path $path -Name $key -ErrorAction SilentlyContinue
        if ($value -ne $PathsAndKeys[$path][$key]) {
            $nonCompliantKeys += "$($path): $($key)"
            Write-Output "Non-compliant: $($path): $($key)"
        }
    }
}

if ($nonCompliantKeys.Length -gt 0) {
    exit 1
} else {
    Write-Output "All keys are compliant"
    exit 0
}
