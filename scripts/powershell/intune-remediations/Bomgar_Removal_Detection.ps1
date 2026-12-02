$registryPaths = @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall",
    "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall"
)

$jumpClientFound = $false

foreach ($path in $registryPaths) {
    $jumpClientFound = Get-ChildItem $path -ErrorAction SilentlyContinue | Where-Object {
        $props = Get-ItemProperty $_.PSPath
        $props.DisplayName -like "BeyondTrust Remote Support Jump Client*"
    }

    if ($jumpClientFound) {
        break
    }
}

if ($jumpClientFound) {
    Write-Output "Jump Client is installed."
    exit 1
} else {
    Write-Output "Jump Client is not installed."
    exit 0
}
