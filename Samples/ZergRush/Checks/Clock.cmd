@echo off
setlocal
cd /d "%~dp0.."
if not exist .local mkdir .local
set "TEMP=%CD%\.local"
set "TMP=%TEMP%"
call Tools\Toolchain.cmd
if errorlevel 1 exit /b 1
cl /nologo /EHsc /std:c++17 /ISources\BeatClock\include Sources\BeatClock\Mixer.cpp Checks\Clock.cpp /Fo.local\ /Fe.local\Clock.exe ole32.lib xaudio2.lib user32.lib
if errorlevel 1 exit /b 1
.local\Clock.exe
