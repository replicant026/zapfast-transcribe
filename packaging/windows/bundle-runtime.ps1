# Copy only the Visual C++ runtime DLLs imported by the release executable.
param(
  [Parameter(Mandatory)][string]$Binary,
  [Parameter(Mandatory)][string]$Destination,
  [string]$Dumpbin
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $Binary -PathType Leaf)) {
  throw "Executable not found: $Binary"
}
if (-not $Dumpbin) {
  $command = Get-Command dumpbin.exe -ErrorAction SilentlyContinue
  if ($command) {
    $Dumpbin = $command.Source
  } else {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
    if (-not (Test-Path -LiteralPath $vswhere)) {
      throw 'vswhere.exe not found; install the Visual C++ build tools.'
    }
    $installation = & $vswhere -latest -products '*' `
      -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 `
      -property installationPath | Select-Object -First 1
    if (-not $installation) { throw 'Visual Studio with the C++ tools was not found.' }
    $Dumpbin = Get-ChildItem (Join-Path $installation 'VC/Tools/MSVC') `
      -Filter dumpbin.exe -Recurse -ErrorAction Stop |
      Where-Object { $_.FullName -match '\\bin\\Hostx64\\x64\\dumpbin\.exe$' } |
      Select-Object -First 1 -ExpandProperty FullName
    if (-not $Dumpbin) { throw 'dumpbin.exe not found; install the Visual C++ build tools.' }
  }
}

$output = & $Dumpbin /nologo /dependents $Binary 2>&1
if ($LASTEXITCODE -ne 0) { throw "dumpbin failed for ${Binary}: $output" }
$runtime = @($output | ForEach-Object {
  if ("$_" -match '^\s+((?:vcruntime|msvcp|msvcr|concrt|vccorlib|vcomp)\d[^\s]*\.dll)\s*$') {
    $Matches[1]
  }
} | Sort-Object -Unique)
if (-not $runtime.Count) {
  Write-Output "PASS: $Binary has no Visual C++ runtime DLLs to bundle."
  exit 0
}

$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
if (-not (Test-Path -LiteralPath $vswhere)) {
  throw 'vswhere.exe not found; install the Visual C++ build tools.'
}
$installation = & $vswhere -latest -products '*' `
  -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 `
  -property installationPath | Select-Object -First 1
if (-not $installation) { throw 'Visual Studio with the C++ tools was not found.' }
$redistRoot = Join-Path $installation 'VC/Redist/MSVC'
$redist = Get-ChildItem $redistRoot -Directory |
  Where-Object { $_.Name -match '^\d+(?:\.\d+){2,}$' } |
  Sort-Object { [version]$_.Name } -Descending |
  ForEach-Object { Join-Path $_.FullName 'x64/Microsoft.VC143.CRT' } |
  Where-Object { Test-Path -LiteralPath $_ -PathType Container } |
  Select-Object -First 1
if (-not $redist) { throw "Visual C++ x64 redistributable files not found under $redistRoot." }

New-Item -ItemType Directory -Force -Path $Destination | Out-Null
foreach ($name in $runtime) {
  $source = Join-Path $redist $name
  if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
    throw "Visual C++ runtime DLL not found: $source"
  }
  Copy-Item -LiteralPath $source -Destination (Join-Path $Destination $name) -Force
}
Write-Output "PASS: bundled Visual C++ runtime DLLs from ${redist}: $($runtime -join ', ')."
