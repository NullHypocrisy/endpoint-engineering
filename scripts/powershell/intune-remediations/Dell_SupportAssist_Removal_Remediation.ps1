<#
.SYNOPSIS
    Removes SupportAssist-related applications.

.DESCRIPTION
    Searches installed applications for DisplayName values containing
    "SupportAssist" and silently uninstalls them.

.NOTES
    Intune Proactive Remediation Script
    Run as SYSTEM
    Run in 64-bit PowerShell
#>

$UninstallPaths = @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
)

function Get-SupportAssistApplications {
    foreach ($Path in $UninstallPaths) {
        Get-ItemProperty -Path $Path -ErrorAction SilentlyContinue |
            Where-Object {
                $_.DisplayName -and
                $_.DisplayName -like "*SupportAssist*"
            }
    }
}

$Applications = Get-SupportAssistApplications

if (-not $Applications) {
    Write-Output "No SupportAssist applications detected."
    exit 0
}

foreach ($Application in $Applications) {

    Write-Output "Processing: $($Application.DisplayName)"

    $UninstallString = $Application.UninstallString
    $QuietUninstallString = $Application.QuietUninstallString

    try {

        #
        # Method 1 - QuietUninstallString
        #
        if ($QuietUninstallString) {

            Write-Output "Using QuietUninstallString"

            Start-Process `
                -FilePath "cmd.exe" `
                -ArgumentList "/c $QuietUninstallString" `
                -Wait `
                -NoNewWindow

            continue
        }

        #
        # Method 2 - MSI uninstall
        #
        if ($UninstallString -match '{[A-Fa-f0-9\-]+}') {

            $ProductCode = $Matches[0]

            Write-Output "Using MSI uninstall: $ProductCode"

            Start-Process `
                -FilePath "msiexec.exe" `
                -ArgumentList "/x $ProductCode /qn /norestart" `
                -Wait `
                -NoNewWindow

            continue
        }

        #
        # Method 3 - Generic uninstall string
        #
        if ($UninstallString) {

            Write-Output "Using UninstallString"

            Start-Process `
                -FilePath "cmd.exe" `
                -ArgumentList "/c $UninstallString /quiet /norestart" `
                -Wait `
                -NoNewWindow
        }
    }
    catch {
        Write-Warning "Failed to uninstall $($Application.DisplayName): $_"
    }
}

#
# Cleanup known remediation folder
#

$CleanupPath = "C:\ProgramData\Dell\SARemediation"

if (Test-Path $CleanupPath) {

    try {
        Remove-Item `
            -Path $CleanupPath `
            -Recurse `
            -Force `
            -ErrorAction Stop

        Write-Output "Removed: $CleanupPath"
    }
    catch {
        Write-Warning "Failed to remove $CleanupPath"
    }
}

#
# Verify removal
#

$RemainingApplications = Get-SupportAssistApplications

if ($RemainingApplications) {

    Write-Output "SupportAssist applications still detected:"

    foreach ($App in $RemainingApplications) {
        Write-Output " - $($App.DisplayName)"
    }

    exit 1
}

Write-Output "All SupportAssist applications successfully removed."
exit 0