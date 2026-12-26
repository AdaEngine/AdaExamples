# Resolve the full import closure from this Swift toolchain. Do not rely on
# a development machine's PATH to locate a missing DLL in a portable build.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Play, [switch]$Install)
$ErrorActionPreference = 'Stop'
$runtime = (swift -print-target-info | ConvertFrom-Json).paths.runtimeLibraryPaths[0]
if ($LASTEXITCODE -or !$runtime) {throw 'Cannot locate the Swift runtime'}
$seen = @{}
function Test-RushImports([string]$binary) {
    $imports = & llvm-readobj --coff-imports $binary | Select-String '^\s*Name:\s*(\S+\.dll)$'
    if ($LASTEXITCODE) {throw "Unable to inspect $binary"}
    foreach ($import in $imports) {
        $name = $import.Matches[0].Groups[1].Value
        if ($seen.ContainsKey($name) -or $name -match '^(api-ms-|ext-ms-)') {continue}
        if ($name -ne [IO.Path]::GetFileName($name)) {throw "Unexpected import $name"}
        $file = Join-Path $runtime $name
        if (!(Test-Path -LiteralPath $file -PathType Leaf)) {
            if (Test-Path -LiteralPath (Join-Path ([Environment]::SystemDirectory) $name) -PathType Leaf) {continue}
            throw "Could not resolve $name imported by $binary"
        }
        $seen[$name] = $true
        $target = Join-Path $Play $name
        if ($Install) {Copy-Item -LiteralPath $file -Destination $target -Force}
        if (!(Test-Path -LiteralPath $target -PathType Leaf) -or
            (Get-FileHash -LiteralPath $target).Hash -ne (Get-FileHash -LiteralPath $file).Hash) {
            throw "Missing or mismatched runtime library $target"
        }
        Test-RushImports $target
    }
}
Test-RushImports (Join-Path $Play 'ZergRush.exe')
if (!$seen.ContainsKey('swiftCore.dll')) {throw 'No Swift runtime found'}
Write-Output "Verified $($seen.Count) runtime libraries"
