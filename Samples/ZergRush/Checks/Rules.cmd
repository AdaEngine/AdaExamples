@echo off
setlocal
cd /d "%~dp0.."
if not exist .local mkdir .local
set "TEMP=%CD%\.local"
set "TMP=%TEMP%"
call Tools\Toolchain.cmd
if errorlevel 1 exit /b 1
if errorlevel 1 exit /b 1
swiftc -O -module-cache-path .local/gamecache Sources/ZergRush/Arena.swift Sources/ZergRush/Combat.swift Sources/ZergRush/Encounter.swift Sources/ZergRush/Pilot.swift Checks/Rules.swift -o .local/Trials.exe
if errorlevel 1 exit /b 1
.local\Trials.exe
exit /b %errorlevel%
