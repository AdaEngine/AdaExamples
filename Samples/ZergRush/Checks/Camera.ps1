# Windows/Vulkan integration test for AdaScene's post-movement camera update.
[CmdletBinding()]
param([string]$Label='ada-camera')
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$prior=@{}
foreach ($key in 'PYTHONPATH','ZG_EXE','TMP','TEMP') {
    $prior[$key]=[Environment]::GetEnvironmentVariable($key,'Process')
}
Push-Location $root
try {
    if (-not $IsWindows) {throw 'Use a Windows desktop with Vulkan and pwsh 7'}
    $env:TMP=Join-Path $root '.local'
    $env:TEMP=$env:TMP
    if (Test-Path '.local\modules') {$env:PYTHONPATH=Join-Path $root '.local\modules'}
    $bin=Get-Item -LiteralPath '.build\x86_64-unknown-windows-msvc\release\ZergRush.exe'
    $env:ZG_EXE=$bin.FullName
    $engine=& .\Tools\Engine.ps1
    $camera=Join-Path $engine 'Sources/AdaScene/3D'
    $inputs=@(Get-Item "$camera/Model3DPlugin.swift","$camera/PerspectiveCamera.swift",
        "$engine/Sources/AdaRender/RenderWorldPlugin.swift")+
        @(Get-ChildItem 'Sources' -Recurse -File)
    if ($inputs | Where-Object LastWriteTimeUtc -gt $bin.LastWriteTimeUtc) {
        throw 'Release executable predates the camera or game sources. Run Build.cmd.'
    }
    Write-Output "Testing $bin $((Get-FileHash $bin.FullName).Hash)"
    foreach ($case in @('mill','breaker','fast')) {
        $parameters=@("$Label-$case",'--validate','--seconds','6')
        if ($case -eq 'breaker') {$parameters+='--heavy'}
        if ($case -eq 'fast') {$parameters+='--fast'}
        & py -3 Checks/motion.py @parameters
        if ($LASTEXITCODE) {throw "Camera test failed on $case"}
        $report=Get-Content -LiteralPath ".local/$Label-$case/motion.log" -Raw
        if ($report -notmatch 'SAGA Vulkan' -or $report -notmatch 'CORE3D pass=\S+:camera .*mrt=true' -or $report -notmatch 'BENCH buffer=') {
            throw "Could not verify completed Core3D Vulkan run on $case"
        }
    }
    # The depth debug view can bypass temporal reconstruction. Also run the
    # final color path to check the weapon and HUD under actual upscaling.
    & py -3 Checks/optics.py "$Label-native"
    if ($LASTEXITCODE) {throw 'Native camera history test failed'}
    & py -3 Checks/optics.py "$Label-color" --fast
    if ($LASTEXITCODE) {throw 'Fast camera test failed'}
    $log=Get-Content -LiteralPath ".local/$Label-colorLight/motion.log" -Raw
    $res=[regex]::Matches($log,'RESOLUTION scene=(\d+)x(\d+) hud=(\d+)x(\d+)') | Select-Object -Last 1
    if (!$res -or [int]$res.Groups[1].Value -ge [int]$res.Groups[3].Value) {throw 'Temporal upscaling was inactive'}
    Write-Output $res.Value
} finally {
    foreach ($key in $prior.Keys) {[Environment]::SetEnvironmentVariable($key,$prior[$key],'Process')}
    Pop-Location
}
