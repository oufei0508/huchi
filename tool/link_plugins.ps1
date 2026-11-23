# Workaround for Windows PCs without Developer Mode (no symlink privilege).
# Flutter needs windows/flutter/ephemeral/.plugin_symlinks/<plugin> links; directory
# junctions work without elevation and Flutter accepts links that already exist.
#
#   flutter pub get            (resolves packages, then fails on symlink creation)
#   powershell -File tool/link_plugins.ps1
#   flutter pub get --offline  (now succeeds)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$depsFile = Join-Path $root '.flutter-plugins-dependencies'
if (-not (Test-Path $depsFile)) { throw 'Run "flutter pub get" first.' }
$deps = Get-Content $depsFile -Raw -Encoding UTF8 | ConvertFrom-Json
$linkDir = Join-Path $root 'windows\flutter\ephemeral\.plugin_symlinks'
New-Item -ItemType Directory -Force $linkDir | Out-Null
foreach ($plugin in $deps.plugins.windows) {
  $link = Join-Path $linkDir $plugin.name
  $target = $plugin.path.TrimEnd('\')
  if (Test-Path $link) {
    $existing = (Get-Item $link -Force).Target
    if ($existing -and ($existing.TrimEnd('\') -eq $target)) { continue }
    # Removes only the junction itself, never the package it points at.
    [System.IO.Directory]::Delete($link, $false)
  }
  New-Item -ItemType Junction -Path $link -Target $target | Out-Null
  Write-Host "linked $($plugin.name)"
}
