param([string]$Port = 'COM4')
$ErrorActionPreference = 'Stop'
$serialTest = [IO.Ports.SerialPort]::new($Port,115200)
$serialTest.DtrEnable = $true
function Read-State {
  $serialTest.DiscardInBuffer()
  $serialTest.WriteLine('STATE')
  Start-Sleep -Milliseconds 200
  $json = ($serialTest.ReadExisting() -split "`r?`n" | Where-Object { $_.StartsWith('{') } | Select-Object -Last 1)
  if (-not $json) { throw '沒有C3狀態資料' }
  return ($json | ConvertFrom-Json).d
}
function Send-Control([string]$command) {
  $serialTest.WriteLine("BLE|$command")
  Start-Sleep -Milliseconds 150
}
function Check([bool]$ok, [string]$message) {
  if (-not $ok) { throw "FAIL: $message" }
  Write-Output "PASS: $message"
}
$initial = $null
try {
  $serialTest.Open()
  Start-Sleep -Milliseconds 350
  $initial = Read-State
  if ($initial[27]) { throw '正在喚醒，先停止測試避免打斷' }
  if (-not $initial[16]) { throw '需先模擬配戴；未點燈' }
  Send-Control 'B:7'
  $nowTest = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
  Send-Control "T:$nowTest,480"
  Send-Control 'M:eye'
  $target = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() + 1212
  Send-Control "H:$target"
  $state = Read-State
  Check ($state[0] -eq 'eye' -and $state[26] -eq $target) '設定排程不打斷舒適光'
  Send-Control 'H:0'
  $state = Read-State
  Check ($state[0] -eq 'eye' -and $state[26] -eq 0) '取消等待排程不打斷舒適光'
  Send-Control "H:$target"
  $serialTest.WriteLine('POWER')
  Start-Sleep -Milliseconds 150
  $state = Read-State
  Check ($state[0] -eq 'off' -and $state[26] -eq $target -and -not $state[27]) '長按關睡前燈仍保留喚醒'
  $serialTest.WriteLine('POWER')
  Start-Sleep -Milliseconds 150
  $state = Read-State
  Check ($state[0] -eq 'eye' -and $state[26] -eq $target) '再次長按恢復舒適光且保留喚醒'
  Send-Control 'M:mood'
  Send-Control 'M:off'
  $state = Read-State
  Check ($state[0] -eq 'off' -and $state[26] -eq $target) '網頁關心情光仍保留喚醒'
  $deadline = [DateTime]::UtcNow.AddSeconds(15)
  do {
    Start-Sleep -Milliseconds 500
    $state = Read-State
  } while (-not $state[27] -and [DateTime]::UtcNow -lt $deadline)
  Check ($state[0] -eq 'wake' -and $state[27]) '關燈後到時仍自動開始喚醒'
  $serialTest.WriteLine('POWER')
  Start-Sleep -Milliseconds 200
  $state = Read-State
  Check ($state[0] -eq 'off' -and -not $state[27] -and $state[26] -eq 0) '喚醒啟動後長按停止這一次喚醒'
  $serialTest.WriteLine('POWER')
  Start-Sleep -Milliseconds 200
  $state = Read-State
  Check ($state[0] -eq 'mood' -and -not $state[27]) '再開燈恢復心情光，不重啟喚醒'
} finally {
  if ($serialTest.IsOpen) {
    if ($initial -and -not $initial[27]) {
      Send-Control 'H:0'
      Send-Control 'M:off'
      Send-Control "B:$($initial[1])"
      if ($initial[26] -gt [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) { Send-Control "H:$($initial[26])" }
    }
    $serialTest.Close()
  }
  $serialTest.Dispose()
}
