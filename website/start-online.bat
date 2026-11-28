@echo off
title PlantGuard - Try online
rem Shares the PlantGuard website from this computer with a public
rem https://...trycloudflare.com link (free Cloudflare Quick Tunnel, no account).
rem Keep this window open while people use the link. Close it to stop.

set "CF=cloudflared"
where cloudflared >nul 2>nul
if errorlevel 1 (
  if exist "%ProgramFiles(x86)%\cloudflared\cloudflared.exe" (
    set "CF=%ProgramFiles(x86)%\cloudflared\cloudflared.exe"
  ) else if exist "%ProgramFiles%\cloudflared\cloudflared.exe" (
    set "CF=%ProgramFiles%\cloudflared\cloudflared.exe"
  ) else (
    echo Cloudflare Tunnel is not installed yet. Installing it now...
    winget install --id Cloudflare.cloudflared -e --accept-source-agreements --accept-package-agreements
    if exist "%ProgramFiles(x86)%\cloudflared\cloudflared.exe" set "CF=%ProgramFiles(x86)%\cloudflared\cloudflared.exe"
    if exist "%ProgramFiles%\cloudflared\cloudflared.exe" set "CF=%ProgramFiles%\cloudflared\cloudflared.exe"
  )
)

echo Starting the PlantGuard web server...
start "PlantGuard web server" /min powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0serve.ps1" -Root "%~dp0webb" -Port 8080
timeout /t 2 /nobreak >nul

echo.
echo ================================================================
echo  Your public link will appear below, ending in .trycloudflare.com
echo  Open it on any phone or computer. Keep this window open.
echo  The link changes every time you start this file.
echo ================================================================
echo.
"%CF%" tunnel --no-autoupdate --http-host-header localhost --url http://localhost:8080
