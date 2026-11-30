@echo off
chcp 65001 >nul
title 拾阶 · 启动中
cd /d E:\学习
set "PATH=E:\APPCreate;%PATH%"

rem 服务已在运行 → 直接打开浏览器
curl -s -o nul -m 2 http://localhost:5173
if %errorlevel%==0 (
  start "" http://localhost:5173
  exit /b
)

rem 没在运行 → 后台启动开发服务，等它就绪后打开页面
echo 正在启动拾阶（首次约需 10 秒）...
start "" /min cmd /c "npm run dev"

set /a tries=0
:wait
timeout /t 2 /nobreak >nul
set /a tries+=1
curl -s -o nul -m 2 http://localhost:5173
if %errorlevel%==0 goto open
if %tries% lss 15 goto wait

echo 启动超时，请手动运行：cd E:\学习 ^&^& npm run dev
pause
exit /b

:open
start "" http://localhost:5173
exit /b
