@echo off
chcp 65001 >nul
cd /d "%~dp0"
set PY=%LOCALAPPDATA%\Programs\Python\Python312\python.exe
if not exist "%PY%" set PY=python

echo 正在啟動記帳伺服器...
start "VoiceExpenseServer" /min "%PY%" server.py
timeout /t 2 /nobreak >nul

echo 正在啟動 Cloudflare 外網穿透，請稍候...
cloudflared.exe tunnel --url http://localhost:8765
pause
