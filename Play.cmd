@echo off
setlocal
cd /d "%~dp0"
set "ROOT=%CD%"
if defined GODOT_EXE set "ENGINE=%GODOT_EXE%"
if not defined ENGINE if exist "%~dp0..\Godot\Godot_v4.8-stable_win64.exe" set "ENGINE=%~dp0..\Godot\Godot_v4.8-stable_win64.exe"
if not defined ENGINE for /f "delims=" %%G in ('where godot.exe 2^>nul') do if not defined ENGINE set "ENGINE=%%G"
if not defined ENGINE (
  echo Godot not found. Install Godot 4.8 and set GODOT_EXE, or open project.godot in Godot.
  pause
  exit /b 1
)
if not exist "%ENGINE%" exit /b 1
if not exist "%ROOT%\userdata\cache" mkdir "%ROOT%\userdata\cache"
if not exist "%ROOT%\userdata\logs" mkdir "%ROOT%\userdata\logs"
if not exist "%ROOT%\userdata\.gdignore" type nul > "%ROOT%\userdata\.gdignore"
set "APPDATA=%ROOT%\userdata\cache"
set "LOCALAPPDATA=%ROOT%\userdata\cache"
set "TEMP=%ROOT%\userdata\cache"
set "TMP=%ROOT%\userdata\cache"
set "CONSOLE=%ENGINE%"
for %%G in ("%ENGINE%") do if exist "%%~dpnG_console.exe" set "CONSOLE=%%~dpnG_console.exe"
"%CONSOLE%" --path "%ROOT%" --headless --editor --import --quit --log-file "%ROOT%\userdata\logs\import.log"
if errorlevel 1 exit /b 1
"%ENGINE%" --path "%ROOT%" --log-file "%ROOT%\userdata\logs\play.log" %*
exit /b %errorlevel%
