#!/usr/bin/env pwsh
# PowerShell 7，使用 x64 Rust 和 Flutter 工具链。
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Push-Location $root
try {
  $manifest = Get-Content -Raw apps/flutter/pubspec.yaml
  if ($manifest -notmatch '(?m)^version:\s*([^+\s]+)') { throw '缺少应用版本号' }
  $version = $Matches[1]
  & "$PSScriptRoot/dev-windows.ps1" -Release -NoRun
  if ($LASTEXITCODE -ne 0) { throw 'Windows 构建失败' }
  $bundle = 'apps/flutter/build/windows/x64/runner/Release'
  foreach ($item in 'mipb_infochecker.exe', 'flutter_windows.dll', 'mipb_ffi.dll', 'data/app.so', 'data/flutter_assets/FontManifest.json') {
    if (!(Test-Path -LiteralPath "$bundle/$item")) { throw "缺少 $item" }
  }
  New-Item -ItemType Directory -Force -Path dist | Out-Null
  $zip = "dist/MiPB-InfoChecker-$version-Windows-x64.zip"
  Compress-Archive -Path "$bundle/*" -DestinationPath $zip -Force
  Get-Item $zip
} finally {
  Pop-Location
}
