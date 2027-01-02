# Packages the PASSNEST browser extension for Chromium (Edge/Chrome/Brave)
# and Mozilla Firefox into dist/extension/.
# Usage: powershell -ExecutionPolicy Bypass -File browser_extension/package.ps1

$ErrorActionPreference = 'Stop'

$extRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = Split-Path -Parent $extRoot
$outDir = Join-Path $repoRoot 'dist\extension'
$stageBase = Join-Path $env:TEMP ("passnest-ext-stage-" + [Guid]::NewGuid().ToString('N'))

New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$sharedFiles = @(
  'background.js',
  'content.js',
  'ui.js',
  'passkey_page.js',
  'passkey_bridge.js',
  'popup.html',
  'popup.css',
  'popup.js'
)

try {
  # 1. Chromium (Edge, Chrome, Brave)
  $chromiumStage = Join-Path $stageBase 'chromium'
  New-Item -ItemType Directory -Force -Path (Join-Path $chromiumStage 'icons') | Out-Null
  Copy-Item (Join-Path $extRoot 'manifest.json') (Join-Path $chromiumStage 'manifest.json')
  foreach ($f in $sharedFiles) {
    Copy-Item (Join-Path $extRoot $f) (Join-Path $chromiumStage $f)
  }
  Copy-Item (Join-Path $extRoot 'icons\*.png') (Join-Path $chromiumStage 'icons')

  $chromiumZip = Join-Path $outDir 'passnest-extension-chromium.zip'
  if (Test-Path $chromiumZip) { Remove-Item -Force $chromiumZip }
  Compress-Archive -Path (Join-Path $chromiumStage '*') -DestinationPath $chromiumZip -CompressionLevel Optimal

  # 2. Firefox (MV3 XPI)
  $firefoxStage = Join-Path $stageBase 'firefox'
  New-Item -ItemType Directory -Force -Path (Join-Path $firefoxStage 'icons') | Out-Null
  Copy-Item (Join-Path $extRoot 'manifest.firefox.json') (Join-Path $firefoxStage 'manifest.json')
  foreach ($f in $sharedFiles) {
    Copy-Item (Join-Path $extRoot $f) (Join-Path $firefoxStage $f)
  }
  Copy-Item (Join-Path $extRoot 'icons\*.png') (Join-Path $firefoxStage 'icons')

  $firefoxZip = Join-Path $outDir 'passnest-extension-firefox.zip'
  $firefoxXpi = Join-Path $outDir 'passnest-extension-firefox.xpi'
  if (Test-Path $firefoxZip) { Remove-Item -Force $firefoxZip }
  if (Test-Path $firefoxXpi) { Remove-Item -Force $firefoxXpi }
  Compress-Archive -Path (Join-Path $firefoxStage '*') -DestinationPath $firefoxZip -CompressionLevel Optimal
  Move-Item -Force $firefoxZip $firefoxXpi

  Write-Output "Packaged Chromium extension: $chromiumZip"
  Write-Output "Packaged Firefox extension:  $firefoxXpi"
}
finally {
  if (Test-Path $stageBase) {
    Remove-Item -Recurse -Force $stageBase
  }
}
