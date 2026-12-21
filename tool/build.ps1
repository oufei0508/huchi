# One-stop checks and builds.
#
#   powershell -File tool/build.ps1 -Target all        (checks + windows + android + package)
#   powershell -File tool/build.ps1 -Target checks     (analyze + unit/widget tests)
#   powershell -File tool/build.ps1 -Target windows
#   powershell -File tool/build.ps1 -Target android
#   powershell -File tool/build.ps1 -Target package    (collect deliverables into ..\dist)
#
# Expects flutter / java on PATH and ANDROID_HOME set (on this PC: `. ..\env.ps1`).
param([ValidateSet('all', 'checks', 'windows', 'android', 'package')][string]$Target = 'all')

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

function Run([string]$what, [scriptblock]$cmd) {
  Write-Host "==> $what" -ForegroundColor Cyan
  & $cmd
  if ($LASTEXITCODE -ne 0) { throw "$what failed (exit $LASTEXITCODE)" }
}

function Ensure-Packages {
  # 1. Resolve packages. On a PC without Developer Mode this can stop while
  #    creating plugin symlinks, or finish without creating them; either way
  #    the package list it writes is all the next step needs.
  #    (cmd /c keeps Flutter's stderr from becoming a PowerShell error.)
  cmd /c "flutter pub get >nul 2>&1"
  if (-not (Test-Path (Join-Path $root '.flutter-plugins-dependencies'))) {
    throw 'flutter pub get did not produce a package list (is Flutter on PATH? network available?)'
  }
  # 2. Make sure every Windows plugin link exists (junctions need no admin
  #    rights; links that are already correct are left alone).
  & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'link_plugins.ps1')
  if ($LASTEXITCODE -ne 0) { throw 'link_plugins.ps1 failed' }
  # 3. Finish generation now that the links exist.
  Run 'flutter pub get' { cmd /c "flutter pub get --offline >nul 2>&1" }
}

# The owner's Google OAuth clients (not in the source archive). Builds made
# without the file still work; users then enter their own clients.
$oauthFile = Join-Path $PSScriptRoot 'google_oauth.local.json'
$oauthDefine = @()
$oauthAndroid = @()
if (Test-Path $oauthFile) {
  $oauthDefine = @("--dart-define-from-file=$oauthFile")
  # Android signs in with the web client ID only. The desktop client's secret
  # stays out of the APKs, where anyone could read it for no benefit.
  $web = (Get-Content $oauthFile -Raw -Encoding UTF8 | ConvertFrom-Json).GOOGLE_WEB_CLIENT_ID
  $oauthAndroid = @("--dart-define=GOOGLE_WEB_CLIENT_ID=$web")
}

function Checks {
  Run 'flutter analyze' { flutter analyze --no-pub }
  Run 'flutter test' { flutter test --no-pub }
}

# Flutter subsets the Material icon font to the icons the app uses, but that
# step is cached by asset inputs only: after Dart code starts using a new icon
# the cached subset can be reused and the new icon renders blank. Removing the
# cached asset bundle forces the subset to be rebuilt.
function Reset-AssetCache {
  foreach ($d in 'build\flutter_assets', 'build\app\intermediates\flutter\release\flutter_assets') {
    $full = Join-Path $root $d
    if (Test-Path $full) { [System.IO.Directory]::Delete($full, $true) }
  }
}

function Windows {
  Reset-AssetCache
  Run 'flutter build windows --release' { flutter build windows --release @oauthDefine }
}

function Android {
  Run 'flutter build apk --debug' { flutter build apk --debug @oauthAndroid }
  # Keep the debug APK: the release build reuses the same output folder.
  Copy-Item build\app\outputs\flutter-apk\app-debug.apk build\app-debug.apk -Force
  Reset-AssetCache
  # One APK per CPU type: a phone only needs its own native libraries, so each
  # file is about a third of a universal APK. Same version code for all of them
  # (see android/gradle.properties).
  Run 'flutter build apk --release --split-per-abi' { flutter build apk --release --split-per-abi @oauthAndroid }
}

# Zips a folder with forward-slash entry names. Windows PowerShell's
# ZipFile.CreateFromDirectory writes backslashes, which unpack as literal
# file names on macOS / Linux.
function New-Zip([string]$sourceDir, [string]$zipPath) {
  if (Test-Path $zipPath) { [System.IO.File]::Delete($zipPath) }
  $base = (Resolve-Path $sourceDir).Path.TrimEnd('\') + '\'
  $zip = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
  try {
    Get-ChildItem $sourceDir -Recurse -File -Force | Sort-Object FullName | ForEach-Object {
      $name = $_.FullName.Substring($base.Length).Replace('\', '/')
      [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
        $zip, $_.FullName, $name, [System.IO.Compression.CompressionLevel]::Optimal) | Out-Null
    }
  } finally { $zip.Dispose() }
}

function Package {
  $dist = Join-Path (Split-Path -Parent $root) 'dist'
  New-Item -ItemType Directory -Force $dist | Out-Null
  Add-Type -AssemblyName System.IO.Compression
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  # Windows PowerShell 5.1 reads BOM-less scripts as ANSI, so the Chinese file
  # names are built from code points to keep this file pure ASCII.
  $shiji = [string][char]0x72D0 + [char]0x5403                       # app name
  $label = $shiji                                                    # file name prefix
  $srcWord = [string][char]0x539F + [char]0x59CB + [char]0x78BC      # "source code"

  # --- Windows portable ZIP: the whole Release folder, exe renamed to the Chinese app name
  $stage = Join-Path $root 'build\stage-windows'
  if (Test-Path $stage) { [System.IO.Directory]::Delete($stage, $true) }
  $app = Join-Path $stage $shiji
  Copy-Item (Join-Path $root 'build\windows\x64\runner\Release') $app -Recurse
  Rename-Item (Join-Path $app 'shiji.exe') "$shiji.exe"
  Copy-Item (Join-Path $root 'README.md'), (Join-Path $root 'LICENSE'), (Join-Path $root 'LICENSE-ART.md'), (Join-Path $root 'docs\GOOGLE_DRIVE_SETUP.md') $app
  $winZip = Join-Path $dist "$label-Windows.zip"
  New-Zip $stage $winZip

  # --- APKs
  Copy-Item (Join-Path $root 'build\app-debug.apk') (Join-Path $dist "$label-debug.apk") -Force
  # arm64-v8a: almost every phone from the last ~8 years. armeabi-v7a: older 32-bit phones.
  $old = Join-Path $dist "$label-release.apk"   # universal APK of versions before 1.3.0
  if (Test-Path $old) { Remove-Item $old -Force }
  foreach ($abi in 'arm64-v8a', 'armeabi-v7a') {
    Copy-Item (Join-Path $root "build\app\outputs\flutter-apk\app-$abi-release.apk") (Join-Path $dist "$label-release-$abi.apk") -Force
  }

  # --- Source ZIP: no build output, caches, machine paths or signing secrets
  $srcStage = Join-Path $root 'build\stage-source\shiji'
  if (Test-Path (Split-Path $srcStage)) { [System.IO.Directory]::Delete((Split-Path $srcStage), $true) }
  $exclude = @('build', '.dart_tool', '.idea', '.gradle', 'ephemeral', '.cxx', 'Pods', '.symlinks', '.git')
  $excludeFiles = @('local.properties', 'key.properties', '*.local.json', '*.jks', '*.keystore', '*.iml',
    '.flutter-plugins-dependencies', 'GeneratedPluginRegistrant.*', 'generated_plugin*', 'Generated.xcconfig',
    'flutter_export_environment.sh')
  & robocopy $root $srcStage /E /XD $exclude /XF $excludeFiles /NFL /NDL /NJH /NJS /NP | Out-Null
  if ($LASTEXITCODE -ge 8) { throw "robocopy failed ($LASTEXITCODE)" }
  $global:LASTEXITCODE = 0
  $srcZip = Join-Path $dist "$label-$srcWord.zip"
  New-Zip (Split-Path $srcStage) $srcZip

  Copy-Item (Join-Path $root 'README.md'), (Join-Path $root 'CHANGELOG.md'), (Join-Path $root 'docs\DEVELOPMENT.md'), (Join-Path $root 'docs\GOOGLE_DRIVE_SETUP.md'), (Join-Path $root 'docs\TEST_REPORT.md') $dist -Force

  $lines = Get-ChildItem $dist -File | Where-Object { $_.Name -ne 'SHA256SUMS.txt' } | Sort-Object Name | ForEach-Object {
    '{0}  {1}' -f (Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLower(), $_.Name
  }
  [System.IO.File]::WriteAllLines((Join-Path $dist 'SHA256SUMS.txt'), $lines, (New-Object System.Text.UTF8Encoding($false)))
  Get-ChildItem $dist -File | Select-Object Name, Length | Format-Table -AutoSize
}

if ($Target -ne 'package') { Ensure-Packages }
switch ($Target) {
  'checks' { Checks }
  'windows' { Windows }
  'android' { Android }
  'package' { Package }
  'all' { Checks; Windows; Android; Package }
}
Write-Host 'Done.' -ForegroundColor Green
