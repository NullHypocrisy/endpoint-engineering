# Get installed .NET versions
$DotNetEntries = Get-ChildItem -Path HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall, HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall |
    Get-ItemProperty |
    Where-Object { $_.DisplayName -like "Microsoft *.NET*" -or $_.DisplayName -like "Microsoft Windows Desktop Runtime*" } |
    Select-Object -ExpandProperty DisplayName

$Script:ExitCode = 0
$DetectedVersions = @{}
$Issues = $null

foreach ($entry in $DotNetEntries) {
    # Detect .NET 3–7
    if ($entry -match "\b([3-7])\.\d+") {
        $lowversion = [regex]::Matches($entry, "\b([1-7])\.(\d+)\.(\d+)\b")
        $Issues = $Issues + " " + $lowversion.Value
        $Script:ExitCode = 1
    }
    
    # Extract all version numbers from the entry
    $versions = [regex]::Matches($entry, "\b([8-10])\.(\d+)\.(\d+)\b")
    foreach ($match in $versions) {
        $major = $match.Groups[1].Value
        $version = $match.Value
        if (-not $DetectedVersions.ContainsKey($major)) {
            $DetectedVersions[$major] = @()
        }
        $DetectedVersions[$major] += $version
    }
}

# Check for multiple versions in .NET 8–10
foreach ($major in $DetectedVersions.Keys) {
    $uniqueVersions = $DetectedVersions[$major] | Sort-Object -Unique
    if ($uniqueVersions.Count -gt 1) {
        $Issues = $Issues + " " + $uniqueVersions
        $Script:ExitCode = 1
    }
}

# Output all issues

if ($Script:ExitCode -eq 1) {
    Write-Output "Remediation required. $Issues"
    exit 1

} else {
    Write-Output "All good, no remediation needed."
    exit 0
}
