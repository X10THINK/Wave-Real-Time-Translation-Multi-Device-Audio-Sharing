# Applies WAVE branding after the official Flutter CLI generates the Android runner.
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$manifest = 'android/app/src/main/AndroidManifest.xml'
if (!(Test-Path $manifest)) {
  Write-Host 'Android runner not found. Run flutter create --platforms=android --project-name wave_flutter . first.'
  exit 1
}
$xml = Get-Content -Raw -Path $manifest
$xml = [regex]::Replace($xml, 'android:label="[^"]*"', 'android:label="Wave"', 1)
[System.IO.File]::WriteAllText((Join-Path $PSScriptRoot $manifest), $xml, [System.Text.UTF8Encoding]::new($false))
$densities = @('mdpi','hdpi','xhdpi','xxhdpi','xxxhdpi')
foreach ($density in $densities) {
  $targetDir = "android/app/src/main/res/mipmap-$density"
  New-Item -ItemType Directory -Force -Path $targetDir | Out-Null
  Copy-Item -Force -Path "assets/native_icons/mipmap-$density/ic_launcher.png" -Destination "$targetDir/ic_launcher.png"
}
Write-Host 'WAVE Android app name and launcher icons applied.'
