# Compare runtime files to the build. With -Archive also run the extracted
# launcher outside the project with a clean profile and only Windows on PATH.
[CmdletBinding()]
param([switch]$Boost, [switch]$Archive)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$tree = if ($Boost) {Join-Path $root '.local\saga\game'} else {$root}
$build = Join-Path $tree '.build\x86_64-unknown-windows-msvc\release'
$dist = $root
$work = $null
function Assert-RushFile([string]$source, [string]$target) {
    if (!(Test-Path -LiteralPath $target -PathType Leaf) -or
        (Get-FileHash -LiteralPath $target).Hash -ne (Get-FileHash -LiteralPath $source).Hash) {
        throw "Missing or changed package file $target"
    }
}
try {
    if ($Archive) {
        $scratch = (Resolve-Path -LiteralPath (Join-Path $root '.local')).Path
        $work = New-Item -ItemType Directory -Path (Join-Path $scratch ('archive-' + [guid]::NewGuid().ToString('N')))
        $dist = Join-Path $work.FullName 'Игра с пробелами'
        [IO.Compression.ZipFile]::ExtractToDirectory((Join-Path $root 'ZergRush-Windows-x64.zip'), $dist)
        Assert-RushFile "$root\README.md" "$dist\README.md"
    }
    $play = Join-Path $dist 'Play'
    Assert-RushFile "$root\.local\StartRush.exe" "$dist\Zerg Rush.exe"
    Assert-RushFile "$build\ZergRush.exe" "$play\ZergRush.exe"
    Assert-RushFile "$root\LICENSE" "$play\Notices\ZergRush-LICENSE.txt"
    Assert-RushFile "$root\Design\Credits.md" "$play\Notices\Credits.md"
    foreach ($file in Get-ChildItem -LiteralPath "$root\Assets" -Recurse -File) {
        Assert-RushFile $file.FullName (Join-Path $play ([IO.Path]::GetRelativePath($root, $file.FullName)))
    }
    $bundles = @(Get-ChildItem -LiteralPath $build -Directory -Filter 'AdaEngine_*.resources')
    if (!$bundles.Count) {throw 'No Ada resource bundles in the release build'}
    foreach ($bundle in $bundles) {
        foreach ($file in Get-ChildItem -LiteralPath $bundle.FullName -Recurse -File) {
            Assert-RushFile $file.FullName (Join-Path $play ([IO.Path]::GetRelativePath($build, $file.FullName)))
        }
    }
    & "$root\Tools\Runtime.ps1" -Play $play
    if ($Archive) {
        $start = [Diagnostics.ProcessStartInfo]::new((Join-Path $dist 'Zerg Rush.exe'))
        $start.UseShellExecute = $false
        $start.WorkingDirectory = $work.FullName
        $start.WindowStyle = 'Hidden'
        $start.Environment['PATH'] = "$env:SystemRoot\System32;$env:SystemRoot"
        $start.Environment['LOCALAPPDATA'] = $work.FullName
        $start.Arguments = '--tour --mute --width 800 --height 510 --hold 0.65'
        $process = [Diagnostics.Process]::Start($start)
        try {
            if (!$process.WaitForExit(60000)) {
                $process.Kill($true)
                $process.WaitForExit()
                throw 'Packaged launcher timed out'
            }
            if ($process.ExitCode) {throw "Launcher exited with $($process.ExitCode)"}
        } finally {$process.Dispose()}
        $log = Get-Content -LiteralPath (Join-Path $work.FullName 'ZergRush\latest.log') -Raw
        $shots = [regex]::Matches($log, '(?m)^SHOT (\d+) ') | ForEach-Object {$_.Groups[1].Value}
        if (($shots -join ',') -ne '0,1,2,3,4,5,6,7,8,9' -or
            $log -notmatch 'CORE3D pass=\S+:camera .*mrt=true' -or $log -notmatch 'TOUR buffer=') {
            throw 'The packaged game did not complete all ten Core3D scenes'
        }
        Write-Output 'PASS ZIP launched with a clean profile and Windows-only PATH'
    }
    Write-Output "PASS packaged build, assets, $($bundles.Count) Ada resource bundles and notices"
} finally {
    if ($work) {
        $path = (Resolve-Path -LiteralPath $work.FullName).Path
        if ((Split-Path -Parent $path) -eq $scratch -and (Split-Path -Leaf $path) -match '^archive-[a-f0-9]{32}$') {
            Remove-Item -LiteralPath $path -Recurse -Force
        }
    }
}
