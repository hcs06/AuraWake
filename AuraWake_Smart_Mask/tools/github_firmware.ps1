param(
  [string]$ApiPath = '/repos/hcs06/AuraWake/actions/runs?per_page=5',
  [string]$DownloadPath
)
$ErrorActionPreference = 'Stop'
# 使用已登入的 Git Credential Manager；不要印出或儲存權杖。
$credentialLines = "protocol=https`nhost=github.com`n`n" | git credential fill
$credentialMap = @{}
foreach ($line in $credentialLines) {
  if ($line -match '^([^=]+)=(.*)$') { $credentialMap[$Matches[1]] = $Matches[2] }
}
if (-not $credentialMap.password) { throw '請先登入 GitHub。' }
$headers = @{ Authorization = "Bearer $($credentialMap.password)"; Accept = 'application/vnd.github+json'; 'X-GitHub-Api-Version' = '2022-11-28' }
$uri = 'https://api.github.com' + $ApiPath
if ($DownloadPath) {
  Invoke-WebRequest -Uri $uri -Headers $headers -OutFile $DownloadPath
  Write-Output "已下載：$DownloadPath"
} else {
  Invoke-RestMethod -Uri $uri -Headers $headers | ConvertTo-Json -Depth 20
}
