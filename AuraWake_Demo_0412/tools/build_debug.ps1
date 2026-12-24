param(
  [Parameter(Mandatory)][string]$FlutterSdk,
  [Parameter(Mandatory)][string]$AndroidSdk,
  [Parameter(Mandatory)][string]$JdkRoot
)
$ErrorActionPreference = 'Stop'
$appSource = Split-Path -Parent $PSScriptRoot
$flutterCommand = Join-Path $FlutterSdk 'bin/flutter.bat'
foreach ($required in @($flutterCommand, (Join-Path $AndroidSdk 'platforms'), (Join-Path $JdkRoot 'bin/java.exe'))) {
  if (-not (Test-Path -LiteralPath $required)) { throw "缺少建置工具：$required" }
}
# Android在Windows拒絕中文專案路徑；複製來源到新的英文暫存目錄，不搬動專題。
$buildRoot = Join-Path ([IO.Path]::GetTempPath()) ('aurawake-build-' + [guid]::NewGuid())
if ($buildRoot -match '[^\x00-\x7F]') { throw 'TEMP路徑也包含非ASCII字元，請選用英文路徑的建置環境。' }
New-Item -ItemType Directory -Path $buildRoot | Out-Null
function Copy-AppSource([string]$From, [string]$To) {
  New-Item -ItemType Directory -Path $To -Force | Out-Null
  foreach ($entry in Get-ChildItem -LiteralPath $From -Force) {
    if ($entry.Name -in @('.git','.dart_tool','.gradle','build','work','.pub-cache','.pub','coverage')) { continue }
    if ($entry.Name -in @('local.properties','key.properties') -or $entry.Extension -in @('.jks','.p12','.keystore')) { continue }
    if ($entry.LinkType) { throw "不複製符號連結：$($entry.FullName)" }
    $target = Join-Path $To $entry.Name
    if ($entry.PSIsContainer) { Copy-AppSource $entry.FullName $target }
    else { Copy-Item -LiteralPath $entry.FullName -Destination $target }
  }
}
Copy-AppSource $appSource $buildRoot
$savedEnvironment = @{}
foreach ($name in @('JAVA_HOME','ANDROID_HOME','ANDROID_SDK_ROOT','CI','FLUTTER_SUPPRESS_ANALYTICS')) {
  $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}
try {
  $env:JAVA_HOME = $JdkRoot
  $env:ANDROID_HOME = $AndroidSdk
  $env:ANDROID_SDK_ROOT = $AndroidSdk
  $env:CI = 'true'
  $env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
  Push-Location $buildRoot
  try {
    & $flutterCommand build apk --debug
    if ($LASTEXITCODE -ne 0) { throw 'APK編譯失敗，請查看上方Gradle錯誤。' }
  } finally { Pop-Location }
  $apkSource = Join-Path $buildRoot 'build/app/outputs/flutter-apk/app-debug.apk'
  if (-not (Test-Path -LiteralPath $apkSource)) { throw '找不到產生的APK。' }
  $versionText = Get-Content (Join-Path $appSource 'pubspec.yaml') -Raw
  $appVersion = [regex]::Match($versionText, '(?m)^version:\s*([^\s+]+)').Groups[1].Value
  $handoff = Join-Path $appSource 'work/handoff'
  New-Item -ItemType Directory -Path $handoff -Force | Out-Null
  $apkTarget = Join-Path $handoff "AuraWake-$appVersion-c3-debug.apk"
  Copy-Item -LiteralPath $apkSource -Destination $apkTarget
  Get-FileHash -LiteralPath $apkTarget -Algorithm SHA256
  Write-Output "可安裝測試檔：$apkTarget"
} finally {
  foreach ($name in $savedEnvironment.Keys) {
    [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name], 'Process')
  }
}
