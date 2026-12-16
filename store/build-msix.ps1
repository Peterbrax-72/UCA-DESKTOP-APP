# Builds an UNSIGNED .msix for Microsoft Store submission (Microsoft signs it on submission).
# Needs: src-tauri/target/release/uca-desktop.exe (from `tauri build`) and backend/dist/uca-server/.
# Identity values must be copied exactly from Partner Center -> Product identity.
$ErrorActionPreference = "Stop"
$root = Resolve-Path (Join-Path $PSScriptRoot "..")
Set-Location $root

foreach ($name in "MSIX_IDENTITY_NAME", "MSIX_PUBLISHER", "MSIX_PUBLISHER_DISPLAY") {
    if (-not [Environment]::GetEnvironmentVariable($name)) {
        Write-Host "::error::Repository variable $name is not set (Settings -> Secrets and variables -> Actions -> Variables)."
        exit 1
    }
}
$identity = $env:MSIX_IDENTITY_NAME
$publisher = $env:MSIX_PUBLISHER
$publisherDisplay = $env:MSIX_PUBLISHER_DISPLAY
# Must equal the app name reserved in Partner Center (Product management -> Product identity / app name)
$appName = if ($env:MSIX_APP_NAME) { $env:MSIX_APP_NAME } else { "Universal Classification Assistant" }

$conf = Get-Content "src-tauri/tauri.conf.json" -Raw | ConvertFrom-Json
$semver = [string]$conf.version
if ($semver -notmatch '^\d+\.\d+\.\d+$') { Write-Host "::error::Version '$semver' must be X.Y.Z"; exit 1 }
$version = "$semver.0"   # MSIX needs 4 parts; the 4th part must stay 0 for Store submissions

$exe = "src-tauri/target/release/uca-desktop.exe"
$server = "backend/dist/uca-server"
$icon = "src-tauri/icons/icon.png"
foreach ($p in $exe, "$server/uca-server.exe", $icon) {
    if (-not (Test-Path $p)) { Write-Host "::error::Missing $p - build steps did not produce it."; exit 1 }
}

$pkg = Join-Path $root "out/pkg"
if (Test-Path $pkg) { Remove-Item $pkg -Recurse -Force }
New-Item -ItemType Directory -Force "$pkg/Assets" | Out-Null
Copy-Item $exe "$pkg/uca-desktop.exe"
Copy-Item $server "$pkg/server" -Recurse

Add-Type -AssemblyName System.Drawing
function New-Logo([string]$path, [int]$w, [int]$h) {
    $src = [System.Drawing.Image]::FromFile((Resolve-Path $icon))
    $bmp = New-Object System.Drawing.Bitmap $w, $h
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.Clear([System.Drawing.Color]::Transparent)
    $side = [Math]::Min($w, $h)
    $g.DrawImage($src, [int](($w - $side) / 2), [int](($h - $side) / 2), $side, $side)
    $g.Dispose(); $src.Dispose()
    $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
}
New-Logo "$pkg/Assets/StoreLogo.png" 50 50
New-Logo "$pkg/Assets/Square44x44Logo.png" 44 44
New-Logo "$pkg/Assets/Square150x150Logo.png" 150 150
New-Logo "$pkg/Assets/Wide310x150Logo.png" 310 150

$manifest = @"
<?xml version="1.0" encoding="utf-8"?>
<Package xmlns="http://schemas.microsoft.com/appx/manifest/foundation/windows10"
         xmlns:uap="http://schemas.microsoft.com/appx/manifest/uap/windows10"
         xmlns:rescap="http://schemas.microsoft.com/appx/manifest/foundation/windows10/restrictedcapabilities"
         IgnorableNamespaces="uap rescap">
  <Identity Name="$identity" Publisher="$publisher" Version="$version" ProcessorArchitecture="x64" />
  <Properties>
    <DisplayName>$appName</DisplayName>
    <PublisherDisplayName>$publisherDisplay</PublisherDisplayName>
    <Logo>Assets\StoreLogo.png</Logo>
  </Properties>
  <Dependencies>
    <TargetDeviceFamily Name="Windows.Desktop" MinVersion="10.0.17763.0" MaxVersionTested="10.0.22621.0" />
  </Dependencies>
  <Resources><Resource Language="en-us" /></Resources>
  <Applications>
    <Application Id="App" Executable="uca-desktop.exe" EntryPoint="Windows.FullTrustApplication">
      <uap:VisualElements DisplayName="$appName"
                          Description="Library cataloguing assistant: DDC, LCSH and call numbers from real bibliographic records."
                          BackgroundColor="#1F3A5F"
                          Square150x150Logo="Assets\Square150x150Logo.png"
                          Square44x44Logo="Assets\Square44x44Logo.png">
        <uap:DefaultTile Wide310x150Logo="Assets\Wide310x150Logo.png" />
      </uap:VisualElements>
    </Application>
  </Applications>
  <Capabilities>
    <Capability Name="internetClient" />
    <rescap:Capability Name="runFullTrust" />
  </Capabilities>
</Package>
"@
Set-Content -Path "$pkg/AppxManifest.xml" -Value $manifest -Encoding UTF8

$makeappx = Get-ChildItem "C:\Program Files (x86)\Windows Kits\10\bin\*\x64\makeappx.exe" -ErrorAction SilentlyContinue |
    Sort-Object FullName -Descending | Select-Object -First 1
if (-not $makeappx) { Write-Host "::error::makeappx.exe (Windows SDK) not found on this runner."; exit 1 }

New-Item -ItemType Directory -Force "out" | Out-Null
$msix = "out/UniversalClassificationAssistant_${version}_x64.msix"
& $makeappx.FullName pack /d $pkg /p $msix /o
if ($LASTEXITCODE -ne 0) { Write-Host "::error::makeappx failed"; exit 1 }
Write-Host "Built $msix"
"MSIX built: $msix (identity $identity, version $version)" | Out-File -Append $env:GITHUB_STEP_SUMMARY
