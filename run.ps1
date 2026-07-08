# Windows driver for the libiomp5 worker-thread leak reproducer.
#
# Builds omp_leak_repro.exe once with MSVC cl.exe from the Build Tools using
# /openmp:llvm (which emits LLVM-libomp-ABI __kmpc_* calls). Links against
# Intel's libiomp5md.lib and blocks auto-linking of vcomp / libomp140 so the
# only OpenMP DLL resolved at load time is libiomp5md.dll.
#
# Then runs the resulting binary twice at OMP_NUM_THREADS=4, once against
# each Intel oneAPI compiler install's libiomp5md.dll (selected via the
# per-run PATH prefix so the loader resolves that copy of the DLL).
#
# Override the Intel or Build Tools paths with -IompDir2025 / -IompDir2026 /
# -Vcvars, or set the corresponding environment variables IOMP_DIR_2025 /
# IOMP_DIR_2026 / VCVARS before invoking.

[CmdletBinding()]
param(
    [string]$Vcvars = $env:VCVARS,
    [string]$IompDir2025 = $env:IOMP_DIR_2025,
    [string]$IompDir2026 = $env:IOMP_DIR_2026,
    [int]$NumThreads = 4,
    [switch]$Clean
)

$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path

if (-not $Vcvars)      { $Vcvars      = 'C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat' }
if (-not $IompDir2025) { $IompDir2025 = 'C:\Program Files (x86)\Intel\oneAPI\compiler\2025.3' }
if (-not $IompDir2026) { $IompDir2026 = 'C:\Program Files (x86)\Intel\oneAPI\compiler\2026.0' }

foreach ($p in @($Vcvars, $IompDir2025, $IompDir2026)) {
    if (-not (Test-Path -LiteralPath $p)) {
        throw "Path not found: $p"
    }
}

# Prefer Intel 2025.3's omp.h for the compile (2026.0's Windows install does
# not ship a top-level omp.h; the header itself is compatible either way).
$iompInclude = Join-Path $IompDir2025 'opt\compiler\include'
if (-not (Test-Path -LiteralPath (Join-Path $iompInclude 'omp.h'))) {
    $iompInclude = Join-Path $IompDir2026 'opt\compiler\include'
}
$iompLib = Join-Path $IompDir2025 'lib\libiomp5md.lib'  # import-lib content is stable
if (-not (Test-Path -LiteralPath $iompLib)) {
    throw "Intel libiomp5md.lib not found at $iompLib"
}

# Import the environment set by vcvars64.bat into this PowerShell session.
function Import-VcvarsEnvironment {
    param([string]$Script)
    Write-Host "Sourcing $Script"
    $tmp = New-TemporaryFile
    try {
        cmd.exe /c "call `"$Script`" >NUL & set" > $tmp
        foreach ($line in Get-Content $tmp) {
            if ($line -match '^([^=]+)=(.*)$') {
                Set-Item -Path ("Env:{0}" -f $matches[1]) -Value $matches[2]
            }
        }
    } finally {
        Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    }
}

Import-VcvarsEnvironment -Script $Vcvars

# Resolve cmake: system install first, fall back to VS-bundled copy.
$cmake = (Get-Command cmake.exe -ErrorAction SilentlyContinue).Source
if (-not $cmake) {
    $bundled = Get-ChildItem "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe" -ErrorAction SilentlyContinue
    if ($bundled) { $cmake = $bundled.FullName }
}
if (-not $cmake) { throw 'cmake.exe not found on PATH and no VS-bundled cmake located.' }
Write-Host "cmake: $cmake"

# Prefer Ninja (VS-bundled or system) so we get a clean, single-config build.
$ninja = (Get-Command ninja.exe -ErrorAction SilentlyContinue).Source
if (-not $ninja) {
    $bundled = Get-ChildItem "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\Common7\IDE\CommonExtensions\Microsoft\CMake\Ninja\ninja.exe" -ErrorAction SilentlyContinue
    if ($bundled) {
        $ninja = $bundled.FullName
        $env:PATH = "$(Split-Path $ninja);$env:PATH"
    }
}
$generator = if ($ninja) { 'Ninja' } else { 'NMake Makefiles' }
Write-Host "generator: $generator"

$build = Join-Path $here 'build-msvc'
if ($Clean -and (Test-Path -LiteralPath $build)) {
    Remove-Item -Recurse -Force -LiteralPath $build
}

& $cmake -S $here -B $build -G $generator `
    -DCMAKE_BUILD_TYPE=Release `
    -DCMAKE_C_COMPILER=cl -DCMAKE_CXX_COMPILER=cl `
    "-DIOMP_LIB=$iompLib" `
    "-DIOMP_INCLUDE=$iompInclude"
if ($LASTEXITCODE -ne 0) { throw "cmake configure failed ($LASTEXITCODE)" }

& $cmake --build $build --config Release
if ($LASTEXITCODE -ne 0) { throw "cmake build failed ($LASTEXITCODE)" }

$bin = Join-Path $build 'omp_leak_repro.exe'
if (-not (Test-Path -LiteralPath $bin)) {
    $bin = Join-Path $build 'Release\omp_leak_repro.exe'
}
if (-not (Test-Path -LiteralPath $bin)) { throw "Built binary not found under $build" }

function Show-DllStamp([string]$Dll) {
    if (Test-Path -LiteralPath $Dll) {
        $v = (Get-Item $Dll).VersionInfo
        "  {0} :: FileVersion={1} ProductVersion={2}" -f $Dll, $v.FileVersion, $v.ProductVersion
    } else {
        "  ${Dll}: MISSING"
    }
}

function Invoke-Run([string]$Tag, [string]$IompDir) {
    $dllDir = Join-Path $IompDir 'bin'
    $dll    = Join-Path $dllDir 'libiomp5md.dll'
    Write-Host "===== $Tag :: $dll ====="
    Show-DllStamp $dll

    $origPath = $env:PATH
    $origOmp  = $env:OMP_NUM_THREADS
    try {
        $env:PATH = "$dllDir;$env:PATH"
        $env:OMP_NUM_THREADS = "$NumThreads"
        & $bin
        if ($LASTEXITCODE -ne 0) { Write-Warning "Run '$Tag' exited $LASTEXITCODE" }
    } finally {
        $env:PATH = $origPath
        if ($null -ne $origOmp) { $env:OMP_NUM_THREADS = $origOmp } else { Remove-Item Env:OMP_NUM_THREADS -ErrorAction SilentlyContinue }
    }
    Write-Host ''
}

Invoke-Run "oneAPI 2025.3 (expected: no leak)" $IompDir2025
Invoke-Run "oneAPI 2026.0 (check for leak)"   $IompDir2026
