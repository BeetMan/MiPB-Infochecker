#!/usr/bin/env pwsh
# 一键：构建 Rust FFI → 构建 Flutter Windows → 启动 App
#
#   pwsh scripts/dev-windows.ps1               构建 debug 并启动
#   pwsh scripts/dev-windows.ps1 -Release      构建 release 并启动
#   pwsh scripts/dev-windows.ps1 -NoRun        只构建
#   pwsh scripts/dev-windows.ps1 -NoRun -DemoFixture apps/flutter/test/fixtures/readall.json
param(
  [switch]$Release,
  [switch]$NoRun,
  [string]$DemoFixture
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

Push-Location $root
try {
  Write-Host '==> 构建 Rust 协议核心（release）'
  cargo build --release -p mipb-ffi
  if ($LASTEXITCODE -ne 0) { throw "cargo build 失败（退出码 $LASTEXITCODE）" }

  Write-Host '==> 构建 Flutter Windows'
  Push-Location (Join-Path $root 'apps/flutter')
  try {
    if ($Release) {
      flutter build windows --release
    } else {
      flutter build windows --debug
    }
    if ($LASTEXITCODE -ne 0) { throw "flutter build windows 失败（退出码 $LASTEXITCODE）" }
  } finally {
    Pop-Location
  }

  if ($NoRun) { exit 0 }

  $mode = if ($Release) { 'Release' } else { 'Debug' }
  $exe = Join-Path $root "apps/flutter/build/windows/x64/runner/$mode/mipb_infochecker.exe"
  if ($DemoFixture) {
    $env:MIPB_DEMO_FIXTURE = (Resolve-Path $DemoFixture).Path
  }
  Write-Host "==> 启动 $exe"
  & $exe
} finally {
  Pop-Location
}
