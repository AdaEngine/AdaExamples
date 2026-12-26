@echo off
setlocal
cd /d "%~dp0"
if not exist .local mkdir .local
set "TEMP=%CD%\.local"
set "TMP=%TEMP%"
set "CLANG_MODULE_CACHE_PATH=%TEMP%\clang"
set "SWIFTPM_MODULECACHE_OVERRIDE=%TEMP%\modules-swift"
pwsh -NoLogo -NoProfile -File Tools\Engine.ps1 -Prepare
if errorlevel 1 exit /b 1
if not defined ADAENGINE_PACKAGE_PATH set "ADAENGINE_PACKAGE_PATH=%CD%\.local\sdk\AdaEngine"
call Tools\Toolchain.cmd
if errorlevel 1 exit /b 1
swift build -c release -j 3 --disable-automatic-resolution %*
exit /b %errorlevel%
