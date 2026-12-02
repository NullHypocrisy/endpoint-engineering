$appPath = "C:\Program Files\WindowsApps\Microsoft.Microsoft3DViewer*"
$app = Get-AppxPackage Microsoft.Microsoft3DViewer

if (Test-Path $appPath -PathType Container) { 
    Write-Output "DETECTED: Microsoft 3D Viewer | Path: $appPath | PS Version: $($PSVersionTable.PSVersion) | AppX Details: $($app.PackageFullName)" 
    exit 1 
} elseif ($app) { 
    Write-Output "DETECTED: Microsoft 3D Viewer | Package: $($app.PackageFullName) | Version: $($app.Version) | PS Version: $($PSVersionTable.PSVersion)" 
    exit 1 
} else { 
    Write-Output "NOT DETECTED: Microsoft 3D Viewer" 
    exit 0 
}
