Install-Module PowerShell -Force
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser

Install-Module Microsoft.Graph -Scope CurrentUser -Force

# Increase the Function Count
$MaximumFunctionCount = 8192
 
# Increase the Variable Count
$MaximumVariableCount = 8192


Import-Module Microsoft.Graph


Connect-MGGraph -Scopes "DeviceManagementConfiguration.Read.All, DeviceManagementConfiguration.ReadWrite.All, DeviceManagementApps.Read.All" -UseDeviceAuthentication
[array]$apps = (Invoke-MgGraphRequest -Uri https://graph.microsoft.com/v1.0/deviceAppManagement/mobileApps -Method GET).value
foreach ($app in $apps){
$targetGroup = (Invoke-MgGraphRequest -Uri "https://graph.microsoft.com/v1.0/deviceAppManagement/mobileApps/$($app.id)/assignments" -Method Get).value.target.groupid
if ($targetGroup){
$targetgroup | foreach {[pscustomobject]@{
AppName = $app.displayname
AssignedGroup = (Get-MgGroup -GroupId $_).displayname}}}}



Get-InstalledModule Microsoft.Graph 