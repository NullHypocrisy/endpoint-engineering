<#
.SYNOPSIS
    Detect Dell SupportAssist-related applications.

.DESCRIPTION
    Searches installed applications for Dell SupportAssist
    products and related SupportAssist components.

    Exit 0 = Not detected
    Exit 1 = Detected

.NOTES
    Intune Proactive Remediation Detection Script
    Run as SYSTEM
    Run in 64-bit PowerShell
#>

$MatchPatterns = @(
    "*SupportAssist*"
)

$UninstallPaths = @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
)

$DetectedApps = @()

foreach ($Path in $UninstallPaths) {

    $Applications = Get-ItemProperty -Path $Path -ErrorAction SilentlyContinue

    foreach ($App in $Applications) {

        if (-not $App.DisplayName) {
            continue
        }

        foreach ($Pattern in $MatchPatterns) {

            if ($App.DisplayName -like $Pattern) {
                $DetectedApps += $App.DisplayName
                break
            }
        }
    }
}

$DetectedApps = $DetectedApps | Sort-Object -Unique

if ($DetectedApps.Count -gt 0) {

    Write-Output "SupportAssist-related applications detected:"

    foreach ($App in $DetectedApps) {
        Write-Output " - $App"
    }

    exit 1
}

Write-Output "No SupportAssist-related applications detected."
exit 0