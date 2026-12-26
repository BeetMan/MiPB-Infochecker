#requires -Version 7.3
# 从已通过桌面自检的 x64 便携包生成 Microsoft Store 的 MSIX。
param(
  [Parameter(Mandatory)][string]$Zip,
  [string]$IdentityName,
  [string]$Publisher,
  [string]$PublisherDisplayName,
  [string]$DisplayName = 'MiPB InfoChecker'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$preview = !$IdentityName -and !$Publisher -and !$PublisherDisplayName
if (!$preview -and !($IdentityName -and $Publisher -and $PublisherDisplayName)) {
  throw '请同时填写 Partner Center 的 IdentityName、Publisher 和 PublisherDisplayName。'
}

$kits = Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'Windows Kits\10\bin'
$sdk = Get-ChildItem "$kits\10.*\x64\makeappx.exe" |
  Sort-Object { [version]$_.Directory.Parent.Name } -Descending | Select-Object -First 1
if (!$sdk) { throw '请安装 Windows 10 或 11 SDK 的 MSIX 打包工具。' }
$makePri = Join-Path $sdk.DirectoryName 'makepri.exe'

function Save-MiPBLogo([string]$Name, [int]$Size) {
  $bitmap = [System.Drawing.Bitmap]::new($Size, $Size)
  $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
  try {
    $graphics.InterpolationMode = 'HighQualityBicubic'
    $graphics.PixelOffsetMode = 'HighQuality'
    $graphics.DrawImage($icon, 0, 0, $Size, $Size)
    $bitmap.Save("$assets\$Name.png", [System.Drawing.Imaging.ImageFormat]::Png)
  } finally {
    $graphics.Dispose()
    $bitmap.Dispose()
  }
}

$work = [IO.Directory]::CreateTempSubdirectory('MiPB-').FullName
try {
  $bundle = "$work\bundle"
  $stage = "$work\package"
  $assets = "$stage\Assets"
  New-Item -ItemType Directory -Path $assets -Force | Out-Null
  Expand-Archive -LiteralPath $Zip -DestinationPath $bundle
  $exe = Get-Item "$bundle\mipb_infochecker.exe"
  $v = $exe.VersionInfo
  $version = "$($v.FileMajorPart).$($v.FileMinorPart).$($v.FileBuildPart)"

  [xml]$manifest = Get-Content -Raw -LiteralPath "$root\apps\flutter\windows\store\AppxManifest.xml"
  $package = $manifest.Package
  # 第四段留给 Microsoft Store，桌面构建号保留在 EXE 中。
  $package.Identity.SetAttribute('Version', "$version.0")
  $package.Properties.DisplayName = $DisplayName
  $package.Applications.Application.VisualElements.SetAttribute('DisplayName', $DisplayName)
  if ($preview) {
    $suffix = 'preview'
    Write-Host '使用预览标识。提交前请改用 Partner Center 分配的产品标识。'
  } else {
    $suffix = 'store'
    $package.Identity.SetAttribute('Name', $IdentityName)
    $package.Identity.SetAttribute('Publisher', $Publisher)
    $package.Properties.PublisherDisplayName = $PublisherDisplayName
  }
  $manifest.Save("$stage\AppxManifest.xml")

  Add-Type -AssemblyName System.Drawing
  $icon = [System.Drawing.Image]::FromFile("$root\apps\flutter\macos\Runner\Assets.xcassets\AppIcon.appiconset\app_icon_1024.png")
  try {
    foreach ($scale in 100, 125, 150, 200, 400) {
      Save-MiPBLogo "StoreLogo.scale-$scale" ([math]::Ceiling(50 * $scale / 100))
      Save-MiPBLogo "Square44x44Logo.scale-$scale" (44 * $scale / 100)
      Save-MiPBLogo "Square150x150Logo.scale-$scale" ([math]::Ceiling(150 * $scale / 100))
    }
    foreach ($size in 16, 24, 32, 48, 64, 256) {
      Save-MiPBLogo "Square44x44Logo.targetsize-$size" $size
      Save-MiPBLogo "Square44x44Logo.targetsize-$($size)_altform-unplated" $size
    }
  } finally {
    $icon.Dispose()
  }

  # 仅对清单和图标生成资源索引，Flutter 自行解析 data 目录。
  & $makePri createconfig /cf "$work\pri.xml" /dq zh-CN /o
  if ($LASTEXITCODE) { throw '生成资源配置失败' }
  & $makePri new /pr $stage /cf "$work\pri.xml" /of "$stage\resources.pri" /o
  if ($LASTEXITCODE) { throw '生成资源索引失败' }
  Copy-Item "$bundle\*" -Destination $stage -Recurse
  New-Item -ItemType Directory -Path "$root\dist" -Force | Out-Null
  $out = "$root\dist\MiPB-InfoChecker-$version-Windows-x64-$suffix.msix"
  & $sdk.FullName pack /d $stage /p $out /o
  if ($LASTEXITCODE) { throw 'MakeAppx 打包或清单验证失败' }
  Get-Item $out
} finally {
  Remove-Item -LiteralPath $work -Recurse -Force
}
