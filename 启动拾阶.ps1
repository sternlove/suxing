# 拾阶启动器（生产模式）：检查 4173 → 没跑就启动，然后打开浏览器
$ErrorActionPreference = 'SilentlyContinue'
$root = 'E:\学习'
Set-Location $root
$env:Path = 'E:\APPCreate;' + $env:Path

function Test-Up($url) {
  try {
    $r = Invoke-WebRequest -Uri $url -TimeoutSec 2 -UseBasicParsing
    return ($r.StatusCode -eq 200)
  } catch { return $false }
}

if (Test-Up 'http://localhost:4173') {
  Start-Process 'http://localhost:4173'
  exit
}

# 启动生产后端（8787）
Start-Process -FilePath 'cmd.exe' -ArgumentList '/c', 'node --disable-warning=ExperimentalWarning src/index.ts' -WorkingDirectory (Join-Path $root 'apps\server') -WindowStyle Minimized

# 启动生产前端预览（4173）
Start-Process -FilePath 'cmd.exe' -ArgumentList '/c', 'npx vite preview' -WorkingDirectory (Join-Path $root 'apps\web') -WindowStyle Minimized

# 等待就绪（最多 30 秒）
for ($i = 0; $i -lt 15; $i++) {
  Start-Sleep -Seconds 2
  if (Test-Up 'http://localhost:4173') { break }
}

Start-Process 'http://localhost:4173'