param([string]$Port = 'COM4')
$ErrorActionPreference = 'Stop'
$serialCheck = [IO.Ports.SerialPort]::new($Port, 115200)
$serialCheck.DtrEnable = $true
$serialCheck.ReadTimeout = 2000
try {
  $serialCheck.Open()
  Start-Sleep -Milliseconds 400
  $cases = @(
    @{ms=0; lit=0}, @{ms=1; lit=1; peak=0},
    @{ms=94; lit=2; peak=1}, @{ms=7499; lit=80; peak=79},
    @{ms=14999; lit=160; peak=159}, @{ms=15000; lit=160; peak=0},
    @{ms=15094; lit=160; peak=1}, @{ms=900000; lit=160}
  )
  $frames = @{}
  foreach ($case in $cases) {
    $serialCheck.DiscardInBuffer()
    $serialCheck.WriteLine("WAKEFRAME:$($case.ms)")
    $response = ''
    $deadline = [DateTime]::UtcNow.AddSeconds(3)
    while ([DateTime]::UtcNow -lt $deadline) {
      try { $response = $serialCheck.ReadLine() } catch [TimeoutException] { continue }
      if ($response -match '\[WAKEFRAME\] ms=(\d+) lit=(\d+) peak=(\d+) first=(\d+) last=(\d+) max=(\d+)') { break }
    }
    if ($response -notmatch '\[WAKEFRAME\] ms=(\d+) lit=(\d+) peak=(\d+) first=(\d+) last=(\d+) max=(\d+)') { throw "未收到畫面 $($case.ms)" }
    $frame = @{ms=[int]$Matches[1];lit=[int]$Matches[2];peak=[int]$Matches[3];first=[int]$Matches[4];last=[int]$Matches[5];max=[int]$Matches[6]}
    if ($frame.ms -ne $case.ms -or $frame.lit -ne $case.lit) { throw "亮燈數量錯誤：$response" }
    if ($case.ContainsKey('peak') -and $frame.peak -ne $case.peak) { throw "光球位置錯誤：$response" }
    if ($case.ms -gt 0 -and $case.ms -lt 14999 -and $frame.last -ne 0) { throw '第一圈尚未經過第160顆卻提早亮起' }
    $frames[$case.ms] = $frame
    Write-Output "PASS $response"
  }
  if ($frames[15000].first -le $frames[1].first) { throw '第二圈光球没有比第一圈亮' }
  if ($frames[900000].first -ne 255 -or $frames[900000].last -ne 255) { throw '完成後沒有保持白天光' }
  Write-Output 'WAKE_FRAME_PASS（使用C3實際動畫演算法；只計算、不點燈）'
} finally {
  if ($serialCheck.IsOpen) { $serialCheck.Close() }
  $serialCheck.Dispose()
}
