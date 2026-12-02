$DCU_folder = "C:\Program Files\Dell\CommandUpdate"
$DCU_exe = "$DCU_folder\dcu-cli.exe"
$ScheduleRegistryPath = "HKLM:\SOFTWARE\DELL\UpdateService\Clients\CommandUpdate\Preferences\Settings\Schedule"
$FilterRegistryPath = "HKLM:\SOFTWARE\DELL\UpdateService\Clients\CommandUpdate\Preferences\Settings\UpdateFilter"
$PopupRegistryPath = "HKLM:\SOFTWARE\DELL\UpdateService\Clients\CommandUpdate\Preferences\Cfg"
$PopupKey = "ShowSetupPopup"

$processName = "DellCommandUpdate"

# Get the process
$process = Get-Process -Name $processName -ErrorAction SilentlyContinue

# Check if the Dell Command Update process is running
if ($process) {
    # Stop the process
    Stop-Process -Name $processName -Force
    Write-Output "$processName has been stopped."
} else {
    Write-Output "$processName is not running."
}


# Check if the popup registry path exists
if (!(Test-Path -Path $PopupRegistryPath)) {
    # Create the registry path if it doesn't exist
    New-Item -Path $PopupRegistryPath -Force | Out-Null
}

# Check if the popup key exists
if (!(Get-ItemProperty -Path $PopupRegistryPath -Name $PopupKey -ErrorAction SilentlyContinue)) {
    # Create the key with a value of 0 if it doesn't exist
    New-ItemProperty -Path $PopupRegistryPath -Name $PopupKey -Value 0 -PropertyType DWORD -Force | Out-Null
} else {
    # Get the value of the DWORD
    $value = Get-ItemPropertyValue -Path $PopupRegistryPath -Name $PopupKey

    # If the value is different from 0, set the value to 0
    if ($value -ne 0) {
        Set-ItemProperty -Path $PopupRegistryPath -Name $PopupKey -Value 0
    }
}



try{
    #Remove old settings in Registry
    Remove-Item -Path $ScheduleRegistryPath -Recurse -ErrorAction SilentlyContinue
    Remove-Item -Path $FilterRegistryPath -Recurse -ErrorAction SilentlyContinue

    # Reset all settings to default
    Start-Process $DCU_exe -ArgumentList '/configure -silent --restoreDefaults' -Wait
    
    # Automatically consent
    Start-Process $DCU_exe -ArgumentList '/configure -silent -userConsent=disable' -Wait

    # Suspend Bitlocker
    Start-Process $DCU_exe -ArgumentList '/configure -silent -autoSuspendBitLocker=enable' -Wait

    # Schedule a monthly update on the last Thursday at 10am
    Start-Process $DCU_exe -ArgumentList '/configure -silent -scheduleMonthly=last,Thu,10:00' -Wait

    # Automatically download and apply the updates then notify the user
    Start-Process $DCU_exe -ArgumentList '/configure -silent -scheduleAction=DownloadInstallAndNotify' -Wait

    # Allow for up to 2 restart deferrals of 4 hours
    Start-Process $DCU_exe -ArgumentList '/configure -silent -systemRestartDeferral=enable -deferralRestartInterval=4 -deferralRestartCount=2' -Wait

    # Only update Drivers, BIOS, and Firmware
    Start-Process $DCU_exe -ArgumentList '/configure -silent -updateType=bios,firmware,driver' -Wait

    # Only install Security, Critical, and Recommended updates
    Start-Process $DCU_exe -ArgumentList '/configure -silent -updateSeverity=security,critical,recommended' -Wait

    # Enable advanced driver restore
    Start-Process $DCU_exe -ArgumentList '/configure -silent -advancedDriverRestore=enable' -Wait

    # Lock all settings
    Start-Process $DCU_exe -ArgumentList '/configure -silent -lockSettings=enable' -Wait

    Write-Output "Configuration completed"
}catch{
    Write-Error $_.Exception
}
