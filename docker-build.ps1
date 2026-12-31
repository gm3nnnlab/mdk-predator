#
# MDK-Predator Docker Build Script for Windows (PowerShell)
#
# This script builds mdk-predator using Docker on Windows
# without any local dependency issues!
#

param(
    [switch]$Clean,
    [switch]$UpdateFirmware,
    [switch]$Ninja,
    [switch]$Shell,
    [switch]$Rebuild,
    [switch]$Help
)

# Colors for output
function Write-Info {
    param([string]$Message)
    Write-Host "[INFO] $Message" -ForegroundColor Green
}

function Write-Warning {
    param([string]$Message)
    Write-Host "[WARN] $Message" -ForegroundColor Yellow
}

function Write-Error {
    param([string]$Message)
    Write-Host "[ERROR] $Message" -ForegroundColor Red
}

function Show-Usage {
    Write-Host @"
Usage: .\docker-build.ps1 [OPTIONS]

Build MDK-Predator using Docker (no local dependencies required!)

OPTIONS:
    -Clean              Clean build (remove previous build artifacts)
    -UpdateFirmware     Fetch the pinned Mayhem version again
    -Ninja              Use Ninja build system (faster than Make)
    -Shell              Open interactive shell in container for debugging
    -Rebuild            Rebuild Docker image (use after pulling updates)
    -Help               Show this help message

EXAMPLES:
    # Standard build
    .\docker-build.ps1

    # Clean build
    .\docker-build.ps1 -Clean

    # Build with Ninja (faster)
    .\docker-build.ps1 -Ninja

    # Clean build with Ninja and update firmware
    .\docker-build.ps1 -Clean -UpdateFirmware -Ninja

    # Open shell for debugging
    .\docker-build.ps1 -Shell

    # Rebuild Docker image (after git pull or build errors)
    .\docker-build.ps1 -Rebuild

TROUBLESHOOTING:
    If you get build errors after pulling updates, try:
    .\docker-build.ps1 -Rebuild -Clean -UpdateFirmware

REQUIREMENTS:
    - Docker Desktop for Windows

OUTPUT:
    Built files will be in: build\docker-output\

"@
}

if ($Help) {
    Show-Usage
    exit 0
}

# Check if Docker is installed
try {
    $null = docker --version
}
catch {
    Write-Error "Docker is not installed!"
    Write-Host ""
    Write-Host "Please install Docker Desktop for Windows:"
    Write-Host "https://docs.docker.com/desktop/install/windows-install/"
    Write-Host ""
    exit 1
}

# Check if docker-compose is available
$UseComposePlugin = $false
try {
    $null = & docker-compose version 2>$null
}
catch {
    try {
        $null = docker compose version
        $UseComposePlugin = $true
    }
    catch {
        Write-Error "docker-compose is not installed!"
        Write-Host ""
        Write-Host "docker-compose is usually included with Docker Desktop."
        Write-Host ""
        exit 1
    }
}

function Invoke-Compose {
    if ($UseComposePlugin) { & docker compose @args } else { & docker-compose @args }
}

# Rebuild image if requested
if ($Rebuild) {
    Write-Info "Rebuilding Docker image..."
    Invoke-Compose build --no-cache
}

# Create output directory
if (!(Test-Path "build\docker-output")) {
    New-Item -ItemType Directory -Path "build\docker-output" | Out-Null
}

# Set environment variables
$env:CLEAN_BUILD = if ($Clean) { "1" } else { "0" }
$env:UPDATE_FIRMWARE = if ($UpdateFirmware) { "1" } else { "0" }

Write-Info "MDK-Predator Docker Build"
Write-Host ""
Write-Info "Configuration:"
Write-Host "  - Clean build: $(if ($Clean) { 'Yes' } else { 'No' })"
Write-Host "  - Update firmware: $(if ($UpdateFirmware) { 'Yes' } else { 'No' })"
Write-Host "  - Build system: $(if ($Ninja) { 'Ninja' } else { 'Make' })"
Write-Host "  - Output directory: build\docker-output\"
Write-Host ""

if ($Shell) {
    Write-Info "Opening interactive shell..."
    Invoke-Compose run --rm mdk-predator-shell
}
else {
    if ($Ninja) {
        Write-Info "Building with Ninja..."
        Invoke-Compose run --rm mdk-predator-build-ninja
    }
    elseif ($Clean) {
        Write-Info "Starting clean build..."
        Invoke-Compose run --rm mdk-predator-build-clean
    }
    else {
        Write-Info "Starting build..."
        Invoke-Compose run --rm mdk-predator-build
    }
    
    if ($LASTEXITCODE -ne 0) {
        Write-Error "Build failed. See the messages above."
        exit 1
    }

    Write-Host ""
    Write-Info "Build completed!"
    Write-Host ""
    Write-Info "Output files:"
    if (Test-Path "build\docker-output") {
        Get-ChildItem "build\docker-output" | Format-Table Name, Length, LastWriteTime
    }
    else {
        Write-Warning "No output files found"
    }
    Write-Host ""
    Write-Info "Next steps: see build\docker-output\README.txt"
    Write-Host "  Install the .ppfw.tar package (firmware and apps together)."
    Write-Host "  Copying only mdk_predator.ppma is not enough."
    Write-Host ""
}
