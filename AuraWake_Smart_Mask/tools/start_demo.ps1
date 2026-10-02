param(
  [ValidateRange(1024, 65535)]
  [int]$Port = 8765
)

$ErrorActionPreference = "Stop"
$demoRoot = Join-Path (Split-Path -Parent $PSScriptRoot) "demo-app"
$serverScript = Join-Path $PSScriptRoot "demo_server.py"

if (-not (Test-Path -LiteralPath (Join-Path $demoRoot "index.html"))) {
  throw "demo-app/index.html was not found"
}

# The helper uses a threaded server and disables browser caching so the page
# always loads the newest controls during firmware testing.
# Prefer Codex's bundled Python, then a normal Python installation.
$codexPythonPattern = Join-Path $env:USERPROFILE ".cache\codex-runtimes\*\dependencies\python\python.exe"
$codexPython = Get-ChildItem -Path $codexPythonPattern -File -ErrorAction SilentlyContinue |
  Select-Object -First 1
$pyLauncher = Get-Command py -ErrorAction SilentlyContinue
$pythonCommand = Get-Command python -ErrorAction SilentlyContinue

Write-Host "AuraWake Demo: http://localhost:$Port"
Write-Host "Keep this window open; press Ctrl+C to stop."

if ($null -ne $codexPython) {
  $codexPythonPath = $codexPython.FullName
  & $codexPythonPath $serverScript --port $Port --directory $demoRoot
  exit $LASTEXITCODE
}

if ($null -ne $pythonCommand -and
    $pythonCommand.Source -notlike "*Microsoft\WindowsApps\python.exe") {
  $pythonCommandPath = $pythonCommand.Source
  & $pythonCommandPath $serverScript --port $Port --directory $demoRoot
  exit $LASTEXITCODE
}

if ($null -ne $pyLauncher) {
  $pyLauncherPath = $pyLauncher.Source
  & $pyLauncherPath -3 $serverScript --port $Port --directory $demoRoot
  exit $LASTEXITCODE
}

throw "Python 3 was not found. Install Python 3 or enable the Windows py launcher."
