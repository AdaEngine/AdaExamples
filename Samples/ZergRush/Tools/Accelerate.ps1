# Windows boost build. Keep the upstream checkout and normal SwiftPM pins intact.
# Requires PowerShell 7, Git, Swift, Vulkan and the toolchain used by Build.cmd.
[CmdletBinding()]
param([switch]$PrepareOnly)
$ErrorActionPreference = 'Stop'
Push-Location (Split-Path -Parent $PSScriptRoot)
$previous = $env:ADAENGINE_SAGA_PACKAGE_PATH
$previousEngine = $env:ADAENGINE_PACKAGE_PATH
try {
    $env:ADAENGINE_PACKAGE_PATH = & "$PSScriptRoot\Engine.ps1" -Prepare
    $saga = Join-Path $PWD '.local\saga\SAGA'
    $game = Join-Path $PWD '.local\saga\game'
    $patch = Join-Path $PWD 'Tools\SAGA-Vulkan.patch'
    $package = Get-Content Package.resolved -Raw | ConvertFrom-Json
    $pin = $package.pins | Where-Object identity -eq 'saga'
    $revision = 'fce0d53d500106a8ab7f58b37d43cc33bba3fa31'
    $patchedTree = 'a163f6c96f4170bc0bcb7edb0dc612d0fdf730b1'
    if ($pin.state.revision -ne $revision) {throw 'The SAGA pin changed. Rebase and retest Tools/SAGA-Vulkan.patch.'}

    # Only the private checkout is patched, never a package cache or a sibling project.
    if (!(Test-Path -LiteralPath $saga)) {
        $from = Join-Path $PWD '.build\checkouts\SAGA'
        if (!(Test-Path -LiteralPath $from)) {$from = $pin.location}
        & git clone --no-checkout --no-hardlinks --config core.autocrlf=false -- $from $saga
        if ($LASTEXITCODE) {throw 'Cannot clone SAGA'}
        & git -C $saga checkout --detach $revision
        if ($LASTEXITCODE) {throw 'Missing pinned SAGA revision'}
        & git -C $saga apply --check --index $patch
        if ($LASTEXITCODE) {throw 'SAGA patch does not apply'}
        & git -C $saga apply --index $patch
        if ($LASTEXITCODE) {throw 'Cannot patch SAGA'}
    }
    if ((& git -C $saga rev-parse HEAD) -ne $revision -or (& git -C $saga write-tree) -ne $patchedTree) {
        throw 'Unexpected revision or index in .local\saga\SAGA. Preserve your edits and move that checkout before rebuilding.'
    }
    & git -C $saga diff --quiet
    if ($LASTEXITCODE -or (& git -C $saga ls-files --others --exclude-standard)) {throw 'Unexpected local edits to the SAGA build copy'}
    & git -C $saga apply --check --index --reverse $patch
    if ($LASTEXITCODE) {throw 'The checked-out edits do not match the shipped SAGA patch'}

    # A separate SwiftPM package keeps the normal Package.resolved reproducible.
    # SwiftPM disallows target source paths outside of the package root.
    New-Item -ItemType Directory -Force -Path $game | Out-Null
    $package.pins = @($package.pins | Where-Object identity -ne 'saga')
    $manifest = Get-Content Package.swift -Raw
    function Write-GameBuildInput([string]$name, [string]$content) {
        $file = Join-Path $game $name
        if (!(Test-Path -LiteralPath $file) -or [IO.File]::ReadAllText($file) -cne $content) {
            [IO.File]::WriteAllText($file, $content)
        }
    }
    Write-GameBuildInput 'Package.swift' $manifest
    Write-GameBuildInput 'Package.resolved' ($package | ConvertTo-Json -Depth 10)
    if (Test-Path -LiteralPath "$game\Sources") {
        foreach ($file in Get-ChildItem -LiteralPath "$game\Sources" -File -Recurse) {
            $name = [IO.Path]::GetRelativePath($game, $file.FullName)
            if (!(Test-Path -LiteralPath $name)) {throw "Stale file in the build copy. Move $game\$name before rebuilding"}
        }
    }
    foreach ($file in Get-ChildItem -LiteralPath Sources -Recurse -File) {
        $dest = Join-Path $game ([IO.Path]::GetRelativePath($PWD.Path, $file.FullName))
        if (!(Test-Path -LiteralPath $dest) -or (Get-FileHash -LiteralPath $dest).Hash -ne (Get-FileHash -LiteralPath $file.FullName).Hash) {
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dest) | Out-Null
            Copy-Item -LiteralPath $file.FullName -Destination $dest -Force
        }
    }
    Write-Output "Vulkan build from pinned SAGA $revision and tree $patchedTree"
    $env:ADAENGINE_SAGA_PACKAGE_PATH = $saga
    if (!$PrepareOnly) {
        & .\Build.cmd --package-path $game
        if ($LASTEXITCODE) {throw 'Accelerated build failed'}
        # Match the asset lookup of a regular build when launching the
        # boosted executable directly, including from the integration tests.
        Copy-Item -LiteralPath 'Assets' -Destination $game -Recurse -Force
    }
} finally {
    $env:ADAENGINE_SAGA_PACKAGE_PATH = $previous
    $env:ADAENGINE_PACKAGE_PATH = $previousEngine
    Pop-Location
}
