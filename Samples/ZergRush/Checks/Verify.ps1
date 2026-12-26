# Run from a desktop session with the game window available.
[CmdletBinding()]
param([switch]$Package,[switch]$Full,[switch]$Film,[switch]$Boost)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$original=@{}
foreach ($key in @('TMP','TEMP','ZG_EXE','PYTHONPATH')) {
    $original[$key]=[Environment]::GetEnvironmentVariable($key,'Process')
}
Push-Location $root
try {
    $tree=if ($Boost) {Join-Path $root '.local\saga\game'} else {$root}
    $build=Join-Path $tree '.build\x86_64-unknown-windows-msvc\release'
    New-Item -ItemType Directory -Force -Path '.local'|Out-Null
    $env:TMP=Join-Path $root '.local'
    $env:TEMP=$env:TMP
    if(Test-Path -LiteralPath '.local\modules') {$env:PYTHONPATH=Join-Path $root '.local\modules'}
    $env:ZG_EXE=if($Package){Join-Path $root 'Play\ZergRush.exe'}else{Join-Path $build 'ZergRush.exe'}
    if (!(Test-Path -LiteralPath $env:ZG_EXE -PathType Leaf)){throw 'Build the target before testing'}
    $target=(Get-FileHash -LiteralPath $env:ZG_EXE).Hash
    if ($Package) {& "$PSScriptRoot\Distribution.ps1" -Boost:$Boost}
    Write-Output "Checking $env:ZG_EXE $target"
    & .\Checks\Rules.cmd
    if ($LASTEXITCODE) {throw 'Combat tests failed'}
    & .\Checks\Clock.cmd
    if ($LASTEXITCODE) {throw 'XAudio2 device required for the clock check'}
    $objects=foreach ($module in 'Compiler','Frontends','Backends','Types','ShaderIR','Validation') {
        (Get-ChildItem "$build\SAGA$module.build\*.o").FullName
    }
    $objects|ForEach-Object {'"'+$_.Replace('\','/')+'"'}|Set-Content -LiteralPath '.local\objects.rsp' -Encoding utf8NoBOM
    & swiftc -O -module-cache-path .local/gamecache -I "$build\Modules" Checks/ShaderCheck.swift '@.local/objects.rsp' -o .local/ShaderCheck.exe
    if ($LASTEXITCODE) {throw 'Shader check compilation failed'}
    & .\.local\ShaderCheck.exe
    if ($LASTEXITCODE) {throw 'Shader check failed'}
    function Invoke-GameCheck([string]$script,[string[]]$parameters) {
        & python "Checks/$script.py" @parameters
        if ($LASTEXITCODE) {throw "Failed $script $parameters"}
    }
    Invoke-GameCheck 'music' @()
    Invoke-GameCheck 'meshes' @()
    Invoke-GameCheck 'capture' @('tour','--width','1152','--height','648')
    Invoke-GameCheck 'input' @()
    Invoke-GameCheck 'rhythm' @()
    Invoke-GameCheck 'play' @('normal')
    if ($Full) {
        Invoke-GameCheck 'motion' @('camera-mill','--validate','--seconds','6')
        Invoke-GameCheck 'motion' @('camera-breaker','--validate','--heavy','--seconds','6')
        Invoke-GameCheck 'motion' @('camera-fast','--validate','--fast','--seconds','6')
        Invoke-GameCheck 'optics' @('shutter')
        Invoke-GameCheck 'optics' @('shutterFast','--fast')
        Invoke-GameCheck 'capture' @('burn','--effects','--width','1280','--height','720')
        Invoke-GameCheck 'play' @('fast','--fast')
        Invoke-GameCheck 'play' @('night','--easy','--second','--survival')
        Invoke-GameCheck 'play' @('idle','--idle')
        Invoke-GameCheck 'results' @()
        Invoke-GameCheck 'capture' @('compact','--width','800','--height','510')
        Invoke-GameCheck 'capture' @('wide','--width','1536','--height','648')
        Invoke-GameCheck 'input' @('--fullscreen')
        Invoke-GameCheck 'contrast' @('tour','compact','wide','--settings')
        Invoke-GameCheck 'profile' @()
    }
    if ($Film) {Invoke-GameCheck 'film' @('replay')}
} finally {
    foreach ($key in $original.Keys) {[Environment]::SetEnvironmentVariable($key,$original[$key],'Process')}
    Pop-Location
}
