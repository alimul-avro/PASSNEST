# Registers the PASSNEST Native Messaging Host (passnest_nmh.exe) in HKCU
# for Microsoft Edge, Google Chrome, Brave, and Mozilla Firefox.
# No administrator privileges required.
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File browser_extension/register_hosts.ps1 [-NmhPath <path>] [-ExtraExtensionIds <id1,id2>]

param(
  [string]$NmhPath = "",
  [string[]]$ExtraExtensionIds = @()
)

$ErrorActionPreference = 'Stop'
$extRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = Split-Path -Parent $extRoot

if ([string]::IsNullOrWhiteSpace($NmhPath)) {
  $NmhPath = Join-Path $repoRoot 'build\windows\x64\runner\Release\passnest_nmh.exe'
}
$NmhPath = [System.IO.Path]::GetFullPath($NmhPath)

if (-not (Test-Path $NmhPath)) {
  throw "Native Messaging host executable not found at: $NmhPath. Build the Windows app first with 'flutter build windows --release'."
}

$defaultChromiumId = 'nomhjoegmfigojflhcpfmaocmngfnibh'
$firefoxId = 'passnest-autofill@passnest.local'

$origins = @("chrome-extension://$defaultChromiumId/")
foreach ($id in $ExtraExtensionIds) {
  $clean = $id.Trim().ToLower()
  if ($clean -match '^[a-p]{32}$') {
    $origin = "chrome-extension://$clean/"
    if ($origins -notcontains $origin) {
      $origins += $origin
    }
  }
}

$manifestDir = Join-Path $env:APPDATA 'com.passnest\passnest\native_messaging'
New-Item -ItemType Directory -Force -Path $manifestDir | Out-Null

$chromiumManifest = Join-Path $manifestDir 'com.passnest.autofill.chromium.json'
$firefoxManifest = Join-Path $manifestDir 'com.passnest.autofill.firefox.json'

@{
  name = 'com.passnest.autofill'
  description = 'PASSNEST Local Offline Autofill Host'
  path = $NmhPath
  type = 'stdio'
  allowed_origins = $origins
} | ConvertTo-Json -Depth 4 | Set-Content -Path $chromiumManifest -Encoding UTF8

@{
  name = 'com.passnest.autofill'
  description = 'PASSNEST Local Offline Autofill Host'
  path = $NmhPath
  type = 'stdio'
  allowed_extensions = @($firefoxId)
} | ConvertTo-Json -Depth 4 | Set-Content -Path $firefoxManifest -Encoding UTF8

$chromiumKeys = @(
  'HKCU:\Software\Microsoft\Edge\NativeMessagingHosts\com.passnest.autofill',
  'HKCU:\Software\Google\Chrome\NativeMessagingHosts\com.passnest.autofill',
  'HKCU:\Software\BraveSoftware\Brave-Browser\NativeMessagingHosts\com.passnest.autofill'
)

foreach ($key in $chromiumKeys) {
  New-Item -Path $key -Force | Out-Null
  Set-ItemProperty -Path $key -Name '(Default)' -Value $chromiumManifest
}

$firefoxKey = 'HKCU:\Software\Mozilla\NativeMessagingHosts\com.passnest.autofill'
New-Item -Path $firefoxKey -Force | Out-Null
Set-ItemProperty -Path $firefoxKey -Name '(Default)' -Value $firefoxManifest

Write-Output "Registered PASSNEST Native Messaging Host -> $NmhPath"
Write-Output "Chromium manifest: $chromiumManifest"
Write-Output "Firefox manifest:  $firefoxManifest"
