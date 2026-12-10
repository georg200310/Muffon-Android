@echo off
cd /d "%~dp0"
if not exist "android\settings.gradle" if not exist "android\settings.gradle.kts" (
  echo Android-Projekt fehlt. Bitte zuerst build-android.bat ausfuehren.
  pause
  exit /b 1
)
call pnpm exec cap open android
