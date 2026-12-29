@echo off
chcp 65001 >nul
setlocal
if "%~1"=="" (
  set ACTION=downgrade
) else (
  set ACTION=%~1
)
set REMOTE_DIR=/home/tvserver/aquos-fw-tool
echo === AQUOS firmware tool: %ACTION% ===
ssh tvserver "test -f %REMOTE_DIR%/aquos_downgrade.sh" >nul 2>&1
if errorlevel 1 (
  echo Uploading tool folder to tvserver:%REMOTE_DIR% ...
  ssh tvserver "mkdir -p %REMOTE_DIR%"
  scp -r "%~dp0." tvserver:%REMOTE_DIR%/
)
ssh tvserver "bash %REMOTE_DIR%/aquos_downgrade.sh %ACTION%"
echo === done (exit %ERRORLEVEL%) ===
endlocal

