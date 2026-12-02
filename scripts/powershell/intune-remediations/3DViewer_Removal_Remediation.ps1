# Intune script to remove Microsoft 3D Viewer
$AppName = "Microsoft.Microsoft3DViewer"
$Script:ExitCode = 0

try {
    # Remove provisioned package
    $provisionedPackage = Get-AppxProvisionedPackage -Online | 
        Where-Object { $_.PackageName -like "*$AppName*" }
    
    if ($provisionedPackage) {
        $provisionedPackage | ForEach-Object {
            try {
                Remove-AppxProvisionedPackage -Online -PackageName $_.PackageName -ErrorAction Stop
            } catch {
                $Script:ExitCode = 1
            }
        }
    }
    
    # Remove for all users since running as SYSTEM
    $packages = Get-AppxPackage -Name $AppName -AllUsers
    
    if ($packages) {
        $packages | ForEach-Object {
            try {
                Remove-AppxPackage -Package $_.PackageFullName -AllUsers -ErrorAction Stop
            } catch {
                $Script:ExitCode = 1
            }
        }
    }
    
    # Final verification
    $remaining = Get-AppxPackage -Name $AppName -AllUsers
    if ($remaining) {
        $Script:ExitCode = 1
    }

} catch {
    $Script:ExitCode = 1
}

exit $Script:ExitCode
