@echo off
setlocal
cd /d "%~dp0.."
if not exist ".local\display" mkdir ".local\display"
set "TEMP=%CD%\.local\display"
set "TMP=%TEMP%"
call Tools\Toolchain.cmd
if errorlevel 1 exit /b 1
cl /nologo /std:c++20 /EHsc /O2 /W4 /utf-8 /permissive- /Fo.local\display\Display.obj /Fe.local\display\Display.exe Checks\Display.cpp windowsapp.lib user32.lib d3d11.lib dwmapi.lib
if errorlevel 1 exit /b 1
