#
# Simple MDK-Predator Build Script for Windows
# Minimal dependencies, clear error messages
#

param(
    [string]$MayhemPath = "",
    [switch]$Help
)

# Colors
function Write-Step {
    param([string]$Message)
    Write-Host "`n==> $Message" -ForegroundColor Cyan
}

function Write-Success {
    param([string]$Message)
    Write-Host "    [OK] $Message" -ForegroundColor Green
}

function Write-Failure {
    param([string]$Message)
    Write-Host "    [ERROR] $Message" -ForegroundColor Red
}

function Show-Help {
    Write-Host @"
Simple MDK-Predator Build Script for Windows
============================================

This script provides a simplified build process with clear error messages.

Usage: .\simple_build_windows.ps1 [-MayhemPath <path>] [-Help]

OPTIONS:
    -MayhemPath <path>    Path to Mayhem firmware source
    -Help                 Show this help

PREREQUISITES:
    1. Git (https://git-scm.com/download/win)
    2. ARM GCC 9.2.1 (python scripts\build_ppma.py --install-toolchain)
    3. CMake 3.16+ (https://cmake.org/download/)
    4. Python 3.7+ (https://www.python.org/downloads/)
    5. Make (via Git Bash, MinGW, or choco install make)

EXAMPLE:
    # Get the compiler and the Mayhem release that is on the device
    python scripts\build_ppma.py --install-toolchain
    python scripts\build_ppma.py --mayhem .\mayhem-firmware --fetch --release v3.0.0

    # Then build
    .\scripts\simple_build_windows.ps1 -MayhemPath .\mayhem-firmware

RECOMMENDED ALTERNATIVE:
    Use WSL (Windows Subsystem for Linux) for best compatibility:
    
    wsl --install
    # Then in WSL:
    ./scripts/build_portapack_app_wsl.sh -i -d

"@
}

# Main script
if ($Help) {
    Show-Help
    exit 0
}

# Get script directory
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir = Split-Path -Parent $ScriptDir

Write-Host ""
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "MDK-Predator Simple Build for Windows" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan

# Step 1: Check Mayhem path
Write-Step "Checking Mayhem firmware location..."

if (-not $MayhemPath) {
    $defaultPath = Join-Path $RootDir "build\mayhem-firmware"
    if (Test-Path $defaultPath) {
        $MayhemPath = $defaultPath
        Write-Success "Using default Mayhem path: $MayhemPath"
    } else {
        Write-Failure "Mayhem firmware path not specified and default not found"
        Write-Host "`nPlease either:"
        Write-Host "  1. Specify path: -MayhemPath <path>"
        Write-Host "  2. Download first:"
        Write-Host "     python scripts\build_ppma.py --mayhem build\mayhem-firmware --fetch"
        exit 1
    }
}

if (-not (Test-Path $MayhemPath)) {
    Write-Failure "Mayhem firmware not found at: $MayhemPath"
    exit 1
}

$cmakeListsPath = Join-Path $MayhemPath "CMakeLists.txt"
if (-not (Test-Path $cmakeListsPath)) {
    Write-Failure "Invalid Mayhem firmware directory (no CMakeLists.txt)"
    exit 1
}

Write-Success "Mayhem firmware found"

# Step 2: Check dependencies
$toolchainBin = Join-Path $RootDir "build\toolchain\gcc-arm-none-eabi-9-2019-q4-major\bin"
$env:Path = $toolchainBin + [IO.Path]::PathSeparator + $env:Path
Write-Step "Checking dependencies..."

$allGood = $true

if (-not (Get-Command arm-none-eabi-gcc -ErrorAction SilentlyContinue)) {
    Write-Failure "ARM GCC not found"
    $allGood = $false
} else {
    Write-Success "ARM GCC found"
}

if (-not (Get-Command cmake -ErrorAction SilentlyContinue)) {
    Write-Failure "CMake not found"
    $allGood = $false
} else {
    Write-Success "CMake found"
}

if (-not (Get-Command python -ErrorAction SilentlyContinue) -and -not (Get-Command python3 -ErrorAction SilentlyContinue)) {
    Write-Failure "Python not found"
    $allGood = $false
} else {
    Write-Success "Python found"
}

if (-not (Get-Command make -ErrorAction SilentlyContinue)) {
    Write-Failure "Make not found"
    $allGood = $false
} else {
    Write-Success "Make found"
}

if (-not $allGood) {
    Write-Host "`nMissing dependencies detected!"
    Write-Host "Please install missing tools or use: .\build_portapack_app.ps1 -InstallDeps"
    Write-Host "`nAlternatively, use WSL for easier setup:"
    Write-Host "  wsl --install"
    Write-Host "  wsl ./scripts/build_portapack_app_wsl.sh -i -d"
    exit 1
}

# Step 3: Build
Write-Step "Building the application..."

$python = Get-Command python, python3 -ErrorAction SilentlyContinue | Select-Object -First 1
& $python.Source (Join-Path $ScriptDir "build_ppma.py") --mayhem $MayhemPath

if ($LASTEXITCODE -ne 0) {
    Write-Failure "Build failed"
    Write-Host "`nRECOMMENDED: Use Docker or WSL instead"
    Write-Host "  .\docker-build.ps1"
    Write-Host "  wsl ./scripts/build_portapack_app_wsl.sh -i -d"
    exit 1
}

Write-Success "Build complete"

# Step 4: Copy output
Write-Step "Copying output files..."

$outputDir = Join-Path $RootDir "build\portapack"
if (-not (Test-Path $outputDir)) {
    New-Item -ItemType Directory -Path $outputDir -Force | Out-Null
}

# Find the .ppma file
$ppmaLocations = @(
    (Join-Path $MayhemPath "build\firmware\application\mdk_predator.ppma"),
    (Join-Path $MayhemPath "firmware\application\external\mdk_predator.ppma"),
    (Join-Path $MayhemPath "build\firmware\application\external\mdk_predator.ppma")
)

$ppmaFile = $null
foreach ($loc in $ppmaLocations) {
    if (Test-Path $loc) {
        $ppmaFile = $loc
        break
    }
}

if (-not $ppmaFile) {
    Write-Failure "Could not find mdk_predator.ppma"
    Write-Host "`nSearched locations:"
    foreach ($loc in $ppmaLocations) {
        Write-Host "  - $loc"
    }
    exit 1
}

Copy-Item -Path $ppmaFile -Destination $outputDir -Force
Copy-Item -Path (Join-Path $RootDir "mdk_predator.conf") -Destination $outputDir -Force

Write-Success "Output copied to: $outputDir"

# Done!
Write-Host ""
Write-Host "========================================" -ForegroundColor Green
Write-Host "BUILD SUCCESSFUL!" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Green
Write-Host ""
Write-Host "Output files:"
Write-Host "  $outputDir\mdk_predator.ppma"
Write-Host "  $outputDir\mdk_predator.conf"
Write-Host ""
Write-Host "Installation:"
Write-Host "  1. Copy mdk_predator.ppma to SD card /APPS/"
Write-Host "  2. Copy mdk_predator.conf to SD card /MDK-PREDATOR/config/"
Write-Host "  3. Insert SD card and launch from PortaPack Apps menu"
Write-Host ""
