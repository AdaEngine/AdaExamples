# Stage a local Windows build next to the source. Never modify the SwiftPM binaries.
[CmdletBinding()]
param([switch]$Build, [switch]$Zip, [switch]$Boost, [switch]$ArchiveOnly)
$ErrorActionPreference = 'Stop'
if ($ArchiveOnly) { $Zip = $true }
Push-Location (Split-Path -Parent $PSScriptRoot)
$stage = $null
try {
    if ($Build) {
        if ($Boost) {& .\Tools\Accelerate.ps1} else {& .\Build.cmd}
        if ($LASTEXITCODE) {throw 'Build failed'}
    }
    & .\Tools\Launch.cmd
    if ($LASTEXITCODE) {throw 'Launcher build failed'}
    $tree = if ($Boost) {Join-Path $PWD '.local\saga\game'} else {$PWD.Path}
    $release = Join-Path $tree '.build\x86_64-unknown-windows-msvc\release'
    $binary = Get-Item -LiteralPath (Join-Path $release 'ZergRush.exe')
    $engine = & "$PSScriptRoot\Engine.ps1"
    $inputs = @(Get-ChildItem 'Sources' -File -Recurse) + @(Get-Item 'Package.swift','Package.resolved')
    $inputs += Get-Item "$engine\Sources\AdaScene\3D\PerspectiveCamera.swift",
        "$engine\Sources\AdaScene\3D\Model3DPlugin.swift","$engine\Sources\AdaRender\RenderWorldPlugin.swift"
    if ($Boost) {$inputs += Get-Item 'Tools\SAGA-Vulkan.patch'}
    if ($inputs | Where-Object LastWriteTimeUtc -gt $binary.LastWriteTimeUtc) {
        throw 'Stale release executable. Run again with -Build.'
    }
    # Keep local additions intact and build archives from a new directory.
    # An obsolete DLL or a personal file in Play must never reach the ZIP.
    $live = Join-Path $PWD 'Play'
    $play = $live
    if ($Zip) {
        $scratch = (Resolve-Path -LiteralPath '.local').Path
        $stage = New-Item -ItemType Directory -Path (Join-Path $scratch ('dist-' + [guid]::NewGuid().ToString('N')))
        $play = Join-Path $stage.FullName 'Play'
    }
    $texts = Join-Path $play 'Notices'
    New-Item -ItemType Directory -Force -Path $texts | Out-Null
    if (!$ArchiveOnly) {
        Copy-Item -LiteralPath '.local\StartRush.exe' -Destination 'Zerg Rush.exe' -Force
    }
    Copy-Item -LiteralPath (Join-Path $release 'ZergRush.exe') -Destination $play -Force
    Copy-Item -LiteralPath 'Assets' -Destination $play -Recurse -Force
    Get-ChildItem -LiteralPath $release -Directory -Filter 'AdaEngine_*.resources' |
        ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $play -Recurse -Force }

    & "$PSScriptRoot\Runtime.ps1" -Play $play -Install
    Copy-Item -LiteralPath 'LICENSE' -Destination (Join-Path $texts 'ZergRush-LICENSE.txt') -Force

    $checkouts = @(Get-ChildItem -LiteralPath (Join-Path $tree '.build\checkouts') -Directory)
    if ($Boost) {$checkouts += Get-Item '.local\saga\SAGA'}
    foreach($d in $checkouts) {
        Get-ChildItem -LiteralPath $d.FullName -File |
            Where-Object { $_.Name -match '^(LICENSE|COPYING|NOTICE)(\.txt)?$' } |
            ForEach-Object {
                Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $texts "$($d.Name)-$($_.BaseName).txt") -Force
            }
    }
    foreach($d in Get-ChildItem -LiteralPath 'Tools\Notices' -File) {
        Copy-Item -LiteralPath $d.FullName -Destination $texts -Force
    }
    $vendors=@{
        'AdaEngine'='LICENSE'
        'AdaEngine-authors'='AUTHORS.md'
        'Box2D'='Sources\box2d\LICENSE'
        'Box3D'='Sources\box3d\LICENSE'
        'Gravity'='Sources\gravity-lang\LICENSE'
        'HarfBuzz'='Sources\harfbuzz\COPYING'
        'miniaudio'='Sources\miniaudio\LICENSE'
        'msdf-atlas-gen'='Sources\msdf-atlas-gen\LICENSE.txt'
        'msdfgen'='Sources\msdf-atlas-gen\msdfgen\LICENSE.txt'
        'FreeType'='Sources\msdf-atlas-gen\freetype\docs\FTL.TXT'
        'Recast'='Sources\RecastNavigation\License.txt'
    }
    foreach ($vendor in $vendors.Keys) {
        Copy-Item -LiteralPath (Join-Path $engine $vendors[$vendor]) -Destination (Join-Path $texts "$vendor.txt") -Force
    }
    Get-Content -LiteralPath "$engine\Sources\msdf-atlas-gen\tinyxml\tinyxml2.h" -TotalCount 22 |
        Set-Content -LiteralPath (Join-Path $texts 'tinyxml2.txt') -Encoding utf8
    Get-Content -LiteralPath "$engine\Sources\libpng\libpng\include\png.h" -TotalCount 159 |
        Set-Content -LiteralPath (Join-Path $texts 'libpng.txt') -Encoding utf8
    Get-Content -LiteralPath "$engine\Sources\CImageDecoder\Vendor\stb_image.h" -Tail 41 |
        Set-Content -LiteralPath (Join-Path $texts 'stb_image.txt') -Encoding utf8
    Copy-Item -LiteralPath 'Design\Credits.md' -Destination $texts -Force
    Write-Output "Staged $($binary.FullName) $((Get-FileHash $binary.FullName).Hash)"
    if ($Zip) {
        if (!$ArchiveOnly) {
            New-Item -ItemType Directory -Path $live -Force | Out-Null
            foreach ($file in Get-ChildItem -LiteralPath $play -Force) {
                Copy-Item -LiteralPath $file.FullName -Destination $live -Recurse -Force
            }
        }
        Copy-Item -LiteralPath '.local\StartRush.exe' -Destination (Join-Path $stage.FullName 'Zerg Rush.exe')
        Copy-Item -LiteralPath 'README.md' -Destination $stage.FullName
        $archive = Join-Path $scratch ($stage.Name + '.zip')
        [IO.Compression.ZipFile]::CreateFromDirectory($stage.FullName, $archive)
        [IO.File]::Move($archive, (Join-Path $PWD 'ZergRush-Windows-x64.zip'), $true)
    }
} finally {
    if ($stage) {
        $path = (Resolve-Path -LiteralPath $stage.FullName).Path
        if ((Split-Path -Parent $path) -eq $scratch -and (Split-Path -Leaf $path) -match '^dist-[a-f0-9]{32}$') {
            Remove-Item -LiteralPath $path -Recurse -Force
        }
    }
    Pop-Location
}
