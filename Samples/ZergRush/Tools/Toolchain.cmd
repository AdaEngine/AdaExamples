@echo off
rem Swift 6.3.1 ships Clang 21. Visual Studio 18 headers require Clang 22.
if /i "%VSCMD_ARG_TGT_ARCH%"=="x64" if "%VisualStudioVersion%"=="17.0" exit /b 0
if defined VSCMD_VER (
    echo Use a fresh terminal or an x64 Visual Studio 2022 developer prompt. 1>&2
    exit /b 1
)
set "ZRG_VS="
set "ZRG_VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if not exist "%ZRG_VSWHERE%" goto :missing
pushd "%ProgramFiles(x86)%\Microsoft Visual Studio\Installer" || goto :missing
for /f "usebackq tokens=*" %%I in (`.\vswhere.exe -latest -version "[17.0,18.0)" -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "ZRG_VS=%%I"
popd
if not defined ZRG_VS goto :missing
call "%ZRG_VS%\Common7\Tools\VsDevCmd.bat" -arch=x64 -host_arch=x64 >nul
exit /b %errorlevel%
:missing
echo Visual Studio with Desktop development with C++ is required. 1>&2
exit /b 1
