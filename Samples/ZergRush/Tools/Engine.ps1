# Resolve an explicit SDK override or prepare the exact Ada revision locally.
# SwiftPM cannot resolve a revision with nested local Gravity and StudioCore packages.
[CmdletBinding()]
param([switch]$Prepare)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$manifest = Get-Content -LiteralPath (Join-Path $root 'Package.swift') -Raw
if ($manifest -notmatch '(?m)^let engineRevision = "([0-9a-f]{40})"') {throw 'Expected an exact Ada revision in Package.swift'}
$revision = $Matches[1]
$repo = 'https://github.com/AdaEngine/Ada.git'
$engine = Join-Path $root '.local\sdk\AdaEngine'
if ($env:ADAENGINE_PACKAGE_PATH) {
    $engine = (Resolve-Path -LiteralPath $env:ADAENGINE_PACKAGE_PATH).Path
} else {
    if (!(Test-Path -LiteralPath $engine) -and $Prepare) {
        $base = Split-Path -Parent $engine
        New-Item -ItemType Directory -Force -Path $base | Out-Null
        $temp = Join-Path $base ('fetch-' + [guid]::NewGuid().ToString('N'))
        & git init --quiet $temp
        if ($LASTEXITCODE) {throw 'Cannot prepare Ada checkout'}
        & git -C $temp remote add origin $repo
        if ($LASTEXITCODE) {throw 'Cannot set Ada remote'}
        & git -C $temp fetch --no-tags --depth=1 origin $revision
        if ($LASTEXITCODE) {throw "Cannot fetch Ada $revision from $repo"}
        & git -C $temp -c core.longpaths=true checkout --detach --quiet $revision
        if ($LASTEXITCODE) {throw 'Cannot check out the requested Ada revision'}
        $source = (Resolve-Path -LiteralPath $temp).Path
        if ((Split-Path -Parent $source) -ne (Resolve-Path -LiteralPath $base).Path -or
            (Split-Path -Parent $engine) -ne (Resolve-Path -LiteralPath $base).Path -or
            (Test-Path -LiteralPath $engine)) {throw 'Unexpected SDK destination'}
        Move-Item -LiteralPath $source -Destination $engine
    }
    if (!(Test-Path -LiteralPath (Join-Path $engine '.git'))) {
        throw 'Missing SDK. Run Build.cmd first or set ADAENGINE_PACKAGE_PATH to an Ada source tree.'
    }
    if ((& git -C $engine rev-parse HEAD) -ne $revision -or
        (& git -C $engine status --porcelain --untracked-files=no)) {
        throw "The cached SDK differs from $revision. Preserve it and move it elsewhere, or select a checkout with ADAENGINE_PACKAGE_PATH."
    }
    if ($LASTEXITCODE) {throw 'SDK verification failed'}
}
foreach ($name in 'Package.swift','Sources\gravity-lang\Package.swift','Editor\StudioCore\Package.swift',
                   'Sources\AdaRender\RenderWorldPlugin.swift','Sources\AdaScene\3D\PerspectiveCamera.swift') {
    if (!(Test-Path -LiteralPath (Join-Path $engine $name) -PathType Leaf)) {throw "Missing $name in $engine"}
}
Write-Output $engine
