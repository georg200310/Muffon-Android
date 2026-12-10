@echo off
setlocal EnableExtensions
cd /d "%~dp0"
title Muffon Android 2.5.0 - Build
cls
echo ================================================================
echo                 MUFFON ANDROID 2.5.0
echo ================================================================
echo.
echo Dieses Fenster bleibt auch bei einem Fehler geoeffnet.
echo Das vollstaendige Protokoll wird in build-android.log gespeichert.
echo.
where powershell.exe >nul 2>nul
if errorlevel 1 (
  echo FEHLER: Windows PowerShell wurde nicht gefunden.
  echo Bitte starte die Datei auf einem normalen Windows-PC.
  goto :finish_error
)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0build-android.ps1"
set "BUILD_EXIT=%ERRORLEVEL%"
echo.
if "%BUILD_EXIT%"=="0" (
  echo ================================================================
  echo BUILD ERFOLGREICH. Die APK liegt im Ordner release.
  echo ================================================================
) else (
  echo ================================================================
  echo BUILD FEHLGESCHLAGEN. Das Fenster bleibt geoeffnet.
  echo Bitte die Datei build-android.log senden.
  echo ================================================================
)
goto :finish

:finish_error
echo.
echo BUILD FEHLGESCHLAGEN.
set "BUILD_EXIT=1"

:finish
echo.
echo Protokoll: %~dp0build-android.log
echo.
pause
exit /b %BUILD_EXIT%
