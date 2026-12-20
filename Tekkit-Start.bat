@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "TEKKIT_DIR=%~dp0"
set "TEKKIT_PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
set "TEKKIT_PY=py.exe"

if not exist "%TEKKIT_DIR%tape_bridge.py" goto missing_bridge
if not exist "%TEKKIT_PS%" goto missing_powershell
where.exe /q py.exe
if errorlevel 1 set "TEKKIT_PY=python.exe"
where.exe /q %TEKKIT_PY%
if errorlevel 1 goto missing_python
where.exe /q cloudflared.exe
if errorlevel 1 goto missing_cloudflared

"%TEKKIT_PS%" -NoLogo -NoProfile -Command "if (Get-NetTCPConnection -State Listen -LocalPort 8765 -ErrorAction SilentlyContinue) { exit 1 }; exit 0"
if errorlevel 1 goto port_busy

start "Tekkit Tape Bridge" "%TEKKIT_PS%" -NoLogo -NoProfile -NoExit -Command "Set-Location -LiteralPath $env:TEKKIT_DIR -ErrorAction Stop; & $env:TEKKIT_PY '.\tape_bridge.py'"
if errorlevel 1 goto start_error
start "Tekkit Cloudflare-Tunnel" "%TEKKIT_PS%" -NoLogo -NoProfile -NoExit -Command "$ready=$false; Write-Host 'Warte auf die lokale Tape Bridge ...'; foreach ($i in 1..30) { try { $r=Invoke-WebRequest -UseBasicParsing -Uri 'http://127.0.0.1:8765/health' -TimeoutSec 1; if ($r.StatusCode -eq 200 -and ([string]$r.Content).Trim() -eq 'Tekkit Tape Bridge OK') { $ready=$true; break } } catch {}; Start-Sleep -Milliseconds 500 }; if ($ready) { & cloudflared.exe tunnel --url 'http://127.0.0.1:8765' } else { Write-Host 'Bridge nicht erreichbar. Pruefe das andere Fenster.' -ForegroundColor Red }"
if errorlevel 1 goto start_error
exit /b 0

:missing_bridge
echo tape_bridge.py fehlt in diesem Ordner.
echo Lege Tekkit-Start.bat neben deine aktuelle tape_bridge.py.
goto fail

:missing_powershell
echo Windows PowerShell konnte nicht gefunden werden.
goto fail

:missing_python
echo Python wurde nicht gefunden. Pruefe py --version in PowerShell.
goto fail

:missing_cloudflared
echo cloudflared wurde nicht gefunden. Pruefe cloudflared --version in PowerShell.
goto fail

:port_busy
echo Port 8765 ist bereits belegt.
echo Beende die alte Tape Bridge oder den Testserver mit Strg+C und versuche es erneut.
goto fail

:start_error
echo Mindestens ein PowerShell-Fenster konnte nicht gestartet werden.
:fail
pause
exit /b 1
