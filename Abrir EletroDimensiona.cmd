@echo off
cd /d "%~dp0"
set LOCAL_CONFIG=
if exist config.local.json set LOCAL_CONFIG=--dart-define-from-file=config.local.json
if not exist build\web\index.html (
  call flutter build web --release --no-web-resources-cdn %LOCAL_CONFIG%
  if errorlevel 1 (
    pause
    exit /b 1
  )
)
node servidor.mjs --abrir
if errorlevel 1 pause
