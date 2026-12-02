﻿function Check-And-Clean-Registry {
    param (
        [string]$regPath
    )

    try {
        $regItem = Get-ItemProperty -Path $regPath -ErrorAction Stop

        $installPath = $null
        if ($regItem.PSObject.Properties.Name -contains 'InstallSource') {
            $installPath = $regItem.InstallSource
        } elseif ($regItem.PSObject.Properties.Name -contains 'BundleCachePath') {
            $installPath = $regItem.BundleCachePath
        }

        if ($installPath -and -not (Test-Path $installPath)) {
            Write-Warning "Install path missing for $($regItem.DisplayName). Removing registry key: $regPath"
            Remove-Item -Path $regPath -Force
        }
    } catch {
        Write-Warning "Registry path not found or inaccessible: $regPath"
    }
}


# Get installed .NET versions

# First pass: Clean invalid registry entries
$initialDotNet = Get-ChildItem -Path HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall, HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall |
                 Get-ItemProperty |
                 Where-Object { $_.DisplayName -like "Microsoft *.NET*" -or $_.DisplayName -like "Microsoft Windows Desktop Runtime*" }
foreach ($entry in $initialDotNet) {
    Check-And-Clean-Registry -regPath $entry.PSPath
}

# Second pass: Re-fetch valid entries after cleanup
$DotNet = Get-ChildItem -Path HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall, HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall | 
          Get-ItemProperty | 
          Where-Object { $_.DisplayName -like "Microsoft *.NET*" -or $_.DisplayName -like "Microsoft Windows Desktop Runtime*" } | 
          Select-Object -Property PSPath, DisplayName, UninstallString

# Extract version number from DisplayName
function Get-Version {
    param ([string]$displayName)
    if ($displayName -match "(\d+\.\d+\.\d+)") {
        return [version]$matches[1]
    }
    return $null
}

# Extract and sort versions
$dotNet8Versions = $DotNet | Where-Object { $_.DisplayName -like "*8.0*" } | ForEach-Object { Get-Version $_.DisplayName }
$dotNet9Versions = $DotNet | Where-Object { $_.DisplayName -like "*9.0*" } | ForEach-Object { Get-Version $_.DisplayName }
$dotNet10Versions = $DotNet | Where-Object { $_.DisplayName -like "*10.0*" } | ForEach-Object { Get-Version $_.DisplayName }

$latestVersion8 = $dotNet8Versions | Sort-Object -Descending | Select-Object -First 1
$latestVersion9 = $dotNet9Versions | Sort-Object -Descending | Select-Object -First 1
$latestVersion10 = $dotNet10Versions | Sort-Object -Descending | Select-Object -First 1

$versionToKeep8 = if ($latestVersion8) { $latestVersion8.ToString() } else { $null }
$versionToKeep9 = if ($latestVersion9) { $latestVersion9.ToString() } else { $null }
$versionToKeep10 = if ($latestVersion10) { $latestVersion10.ToString() } else { $null }

# Uninstall outdated .NET versions
$DotNet | Where-Object { 
    ($_.DisplayName -like "*8.0*" -and $_.DisplayName -notlike "*$versionToKeep8*") -or
    ($_.DisplayName -like "*9.0*" -and $_.DisplayName -notlike "*$versionToKeep9*") -or
    ($_.DisplayName -like "*10.0*" -and $_.DisplayName -notlike "*$versionToKeep10*") -or
    ($_.DisplayName -like "*3.*" -or $_.DisplayName -like "*5.*" -or $_.DisplayName -like "*6.*"-or $_.DisplayName -like "*7.*")
} | ForEach-Object {
    # Check and clean registry if InstallSource is missing
    Check-And-Clean-Registry -regPath $_.PSPath

    # Proceed with uninstall if still valid
    if ($_.UninstallString -like "msiexec.exe*") {
        Write-Host "Uninstalling $($_.DisplayName)....msi"
        $uninstallArgs = $_.UninstallString -replace "msiexec.exe", "" -replace "/X", ""
        Start-Process msiexec.exe -ArgumentList "/X $uninstallArgs /qn" -Wait
    } elseif ($_.UninstallString -like "*ProgramData*") {
        Write-Host "Uninstalling $($_.DisplayName)....exe"
        cmd /c $_.UninstallString /silent
    }
}

Write-Output "Outdated .NET versions removed, except $versionToKeep10, $versionToKeep9, $versionToKeep8"
