$ProgressPreference = 'SilentlyContinue'
Write-Host "Fetching latest .NET 8 Desktop Runtime for Windows x64..."

# Get official release metadata for .NET 8
$metadataUrl = "https://dotnetcli.blob.core.windows.net/dotnet/release-metadata/8.0/releases.json"
$metadata = Invoke-RestMethod -Uri $metadataUrl

# Get the latest release version
$latestVersion = $metadata.'latest-release'
Write-Host "Latest version: $latestVersion"

# Find the corresponding release info for this version
$latestRelease = $metadata.releases | Where-Object { $_.'release-version' -eq $latestVersion } | Select-Object -First 1

# Check if the release has windowsdesktop files
if ($latestRelease -and $latestRelease.windowsdesktop) {
    Write-Host "Found windowsdesktop files for version $latestVersion"
    
    # Extract the files array from the release metadata
    $desktopFiles = $latestRelease.windowsdesktop.files
    
    # Find the desktop runtime installer for win-x64 (filter for .exe files)
    $desktopRuntime = $desktopFiles | Where-Object { $_.rid -eq "win-x64" -and $_.'name' -like "*.exe" } | Select-Object -First 1
    
    if ($desktopRuntime) {
        # Extract URL from the found file
        $url = $desktopRuntime.url
        $installerPath = "$env:TEMP\windowsdesktop-runtime-$latestVersion-installer.exe"
        
        Write-Host "Downloading .NET Desktop Runtime version $latestVersion from: $url"
        
        # Download the installer
        Invoke-WebRequest -Uri $url -OutFile $installerPath
        
        Write-Host "Installing .NET 8 Desktop Runtime version $latestVersion silently..."
        
        # Install the runtime
        Start-Process -FilePath $installerPath -ArgumentList "/install /quiet /norestart" -Wait
        
        Write-Host ".NET 8 Desktop Runtime version $latestVersion installation completed successfully."
    } else {
        Write-Error "Failed to locate the .NET 8 Desktop Runtime installer for win-x64."
    }
} else {
    Write-Error "No valid windowsdesktop files found for the latest release version."
}
