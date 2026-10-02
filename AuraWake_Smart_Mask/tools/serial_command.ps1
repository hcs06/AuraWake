param(
  [Parameter(Mandatory = $true)]
  [string]$Port,

  [Parameter(Mandatory = $true)]
  [string]$Command,

  [int]$ListenSeconds = 12,

  [switch]$Timestamp
)

$ErrorActionPreference = "Stop"
if ($Command -notmatch '^(STATE|SENSORS|SENSORSTREAM|SELFTEST|OFF|BLE\|.{1,63})$') {
  throw "Command must be STATE, SENSORS, SENSORSTREAM, SELFTEST, OFF, or BLE|<control-command>."
}
$serialPort = [System.IO.Ports.SerialPort]::new(
  $Port,
  115200,
  [System.IO.Ports.Parity]::None,
  8,
  [System.IO.Ports.StopBits]::One
)
$serialPort.DtrEnable = $false
$serialPort.RtsEnable = $false
$serialPort.NewLine = "`n"

try {
  $serialPort.Open()
  $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
  Start-Sleep -Milliseconds 900
  $serialPort.WriteLine($Command)
  $deadline = [DateTime]::UtcNow.AddSeconds($ListenSeconds)
  while ([DateTime]::UtcNow -lt $deadline) {
    $chunk = $serialPort.ReadExisting()
    if (-not [string]::IsNullOrEmpty($chunk)) {
      if ($Timestamp) {
        Write-Host ("[{0,7:N3}s] " -f $stopwatch.Elapsed.TotalSeconds) -NoNewline
      }
      Write-Host $chunk -NoNewline
    }
    Start-Sleep -Milliseconds 100
  }
}
finally {
  if ($serialPort.IsOpen) {
    $serialPort.Close()
  }
  $serialPort.Dispose()
}
