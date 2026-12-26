@echo off
setlocal
cd /d "%~dp0.."
if not exist .local mkdir .local
set "TEMP=%CD%\.local"
set "TMP=%TEMP%"
call Tools\Toolchain.cmd
if errorlevel 1 exit /b 1
rc /nologo /fo .local\Launch.res Tools\Launch.rc
if errorlevel 1 exit /b 1
cl /nologo /W4 /EHsc /O2 /MT /utf-8 /std:c++17 Tools\Launch.cpp .local\Launch.res /Fo.local\Launch.obj /Fe.local\StartRush.exe user32.lib gdi32.lib /link /SUBSYSTEM:WINDOWS
exit /b %errorlevel%
