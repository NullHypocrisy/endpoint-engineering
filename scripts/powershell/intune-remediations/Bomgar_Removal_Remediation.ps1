# Step 1: Find all Jump Client registry keys
$jumpClientKeys = @()
$registryPaths = @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall",
    "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall"
)

foreach ($path in $registryPaths) {
    $jumpClientKeys += Get-ChildItem $path -ErrorAction SilentlyContinue | Where-Object {
        (Get-ItemProperty $_.PSPath).DisplayName -like "BeyondTrust Remote Support Jump Client*"
    }
}

# Step 2: Uninstall each Jump Client
foreach ($key in $jumpClientKeys) {
    $props = Get-ItemProperty $key.PSPath
    if ($props.UninstallString -match "/X\{([A-Z0-9\-]+)\}") {
        $productCode = $matches[1]
        Write-Output "Uninstalling: $($props.DisplayName) - {$productCode}"
        Start-Process "msiexec.exe" -ArgumentList "/x{$productCode}", "/quiet", "/norestart" -Wait
    } else {
        Write-Output "WARNING: Uninstall string not valid for $($props.DisplayName)"
    }
}

# Step 3: Check for leftover files
$pathsToCheck = @(
    "C:\Program Files\Bomgar",
    "C:\Program Files (x86)\Bomgar",
    "C:\Program Files\BeyondTrust",
    "C:\Program Files (x86)\BeyondTrust"
)

foreach ($path in $pathsToCheck) {
    if (Test-Path $path) {
        Write-Output "WARNING: Files still exist at $path"
    }
}

# Step 4: Force-remove registry keys
foreach ($key in $jumpClientKeys) {
    if (Test-Path $key.PSPath) {
        Write-Output "Force-removing registry key: $($key.Name)"
        Remove-Item $key.PSPath -Force
    } else {
        Write-Output "Registry key already removed: $($key.Name)"
    }
}

Write-Output "Remediation complete."
