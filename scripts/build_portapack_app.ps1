#
# MDK-Predator PortaPack Application Build Script for Windows
# PowerShell script to build PortaPack Mayhem external application
#

param(
    [string]$MayhemPath = "",
    [string]$OutputDir = "",
    [switch]$Clean,
    [switch]$InstallDeps,
    [switch]$DownloadFirmware,
    [string]$Release = "",
    [string]$FirmwareVersion = "",
    [switch]$Help
)

# Script configuration
$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir = Split-Path -Parent $ScriptDir
$DefaultMayhemClonePath = Join-Path $RootDir "build\mayhem-firmware"

# Compiler that Mayhem releases are built with, once -InstallDeps got it
$ToolchainBin = Join-Path $RootDir "build\toolchain\gcc-arm-none-eabi-9-2019-q4-major\bin"
$env:Path = $ToolchainBin + [IO.Path]::PathSeparator + $env:Path

# Default output directory
if (-not $OutputDir) {
    $OutputDir = Join-Path $RootDir "build\portapack"
}

# Colors for output
function Write-Info {
    param([string]$Message)
    Write-Host "[INFO] $Message" -ForegroundColor Green
}

function Write-Warning-Custom {
    param([string]$Message)
    Write-Host "[WARN] $Message" -ForegroundColor Yellow
}

function Write-Error-Custom {
    param([string]$Message)
    Write-Host "[ERROR] $Message" -ForegroundColor Red
}

function Show-Usage {
    Write-Host @"
MDK-Predator PortaPack Application Build Script for Windows
============================================================

Usage: .\build_portapack_app.ps1 [OPTIONS]

Build MDK-Predator as a PortaPack Mayhem external application.

OPTIONS:
    -MayhemPath <path>     Path to PortaPack Mayhem firmware source
    -OutputDir <path>      Output directory for built application
                           Default: build\portapack
    -Clean                 Clean before building
    -InstallDeps           Install required dependencies (ARM toolchain, CMake, Python)
    -DownloadFirmware      Download the Mayhem firmware source
    -Release <tag>         Mayhem release to download (default: latest stable)
    -FirmwareVersion <v>   Version shown on the device, if the source is not at a release
    -Help                  Show this help message

EXAMPLES:
    # Install dependencies and download firmware automatically
    .\build_portapack_app.ps1 -InstallDeps -DownloadFirmware

    # Build with Mayhem firmware at specific path
    .\build_portapack_app.ps1 -MayhemPath "C:\portapack-mayhem"

    # Install deps, download firmware, and build in one command
    .\build_portapack_app.ps1 -InstallDeps -DownloadFirmware

    # Clean build
    .\build_portapack_app.ps1 -MayhemPath "C:\portapack-mayhem" -Clean

    # Custom output directory
    .\build_portapack_app.ps1 -MayhemPath "C:\portapack-mayhem" -OutputDir "C:\output"

REQUIREMENTS:
    - PortaPack Mayhem firmware source (can be auto-downloaded with -DownloadFirmware)
    - ARM GCC 9.2.1, the compiler of the Mayhem releases (can be auto-installed with -InstallDeps)
    - CMake 3.16+ (can be auto-installed with -InstallDeps)
    - Python 3.7+ (can be auto-installed with -InstallDeps)
    - GNU Make (can be auto-installed with -InstallDeps)

NOTES:
    - Ensure all dependencies are in your PATH
    - Build process integrates MDK-Predator with Mayhem firmware
    - Output will be a .ppma file for PortaPack
    - Use -InstallDeps to install via Chocolatey (requires admin rights)

ALTERNATIVE: WSL (Windows Subsystem for Linux)
    For a more reliable build experience on Windows, consider using WSL:
    1. Install WSL: wsl --install
    2. Install Debian/Ubuntu from Microsoft Store
    3. Run: scripts/build_portapack_app_wsl.sh -i -d

    WSL provides a native Linux environment and often has better compatibility
    with ARM toolchains and build tools.

"@
}

function Test-Dependency {
    param(
        [string]$Command,
        [string]$Name,
        [string]$VersionArg = "--version"
    )

    Write-Info "Checking for $Name..."

    $result = Get-Command $Command -ErrorAction SilentlyContinue
    if (-not $result) {
        Write-Error-Custom "$Name not found. Please install $Name."
        return $false
    }

    Write-Info "$Name found: $($result.Path)"

    if ($VersionArg) {
        try {
            $versionOutput = & $Command $VersionArg 2>&1 | Select-Object -First 1
            Write-Info "Version: $versionOutput"
        } catch {
            # Version check failed, but tool exists
        }
    }

    return $true
}

function Install-Dependencies {
    Write-Info "Installing build dependencies using Chocolatey..."
    Write-Host ""

    # Check if running as administrator
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

    if (-not $isAdmin) {
        Write-Error-Custom "Administrator privileges required to install dependencies"
        Write-Host ""
        Write-Host "Please run PowerShell as Administrator and try again:"
        Write-Host "  Right-click PowerShell -> Run as Administrator"
        Write-Host ""
        Write-Host "Alternatively, install dependencies manually:"
        Write-Host "  - ARM GCC 9.2.1: python scripts\build_ppma.py --install-toolchain"
        Write-Host "  - CMake: https://cmake.org/download/"
        Write-Host "  - Python: https://www.python.org/downloads/"
        Write-Host "  - Git: https://git-scm.com/download/win"
        Write-Host "  - Make: choco install make (or via MinGW/Cygwin)"
        Write-Host ""
        exit 1
    }

    # Check if Chocolatey is installed
    $chocoInstalled = $null -ne (Get-Command choco -ErrorAction SilentlyContinue)

    if (-not $chocoInstalled) {
        Write-Info "Chocolatey not found. Installing Chocolatey..."
        Write-Host ""

        Set-ExecutionPolicy Bypass -Scope Process -Force
        [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor 3072

        try {
            Invoke-Expression ((New-Object System.Net.WebClient).DownloadString('https://community.chocolatey.org/install.ps1'))
            Write-Info "Chocolatey installed successfully"
        } catch {
            Write-Error-Custom "Failed to install Chocolatey: $_"
            Write-Host ""
            Write-Host "Please install Chocolatey manually from: https://chocolatey.org/install"
            Write-Host "Then run this script again with -InstallDeps"
            exit 1
        }

        # Refresh environment variables
        $env:Path = [System.Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [System.Environment]::GetEnvironmentVariable("Path","User")
    }

    Write-Info "Installing dependencies via Chocolatey..."
    Write-Host ""

    # Install CMake
    Write-Info "Installing CMake..."
    choco install cmake -y

    # Install Python
    Write-Info "Installing Python..."
    choco install python -y

    # Install Git
    Write-Info "Installing Git..."
    choco install git -y

    # Install Make and build tools
    Write-Info "Installing Make and build tools..."
    choco install make -y

    # Install MinGW for better Windows build compatibility
    Write-Info "Installing MinGW..."
    choco install mingw -y

    # Install Ninja as an alternative build system
    Write-Info "Installing Ninja build system..."
    choco install ninja -y

    # Refresh environment variables
    $env:Path = $ToolchainBin + ";" + [System.Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [System.Environment]::GetEnvironmentVariable("Path","User")

    Invoke-BuildPpma @("--install-toolchain")
    if ($LASTEXITCODE -ne 0) {
        Write-Error-Custom "Failed to install ARM GCC"
        exit 1
    }

    Write-Host ""
    Write-Info "Dependencies installed successfully!"
    Write-Info "You may need to restart your terminal or computer for PATH changes to take effect."
    Write-Host ""
}

function Invoke-BuildPpma {
    param([string[]]$Arguments)

    $python = Get-Command python, python3 -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $python) {
        Write-Error-Custom "Python not found. Please install Python 3.7+."
        exit 1
    }
    & $python.Source (Join-Path $ScriptDir "build_ppma.py") @Arguments
}

function Download-MayhemFirmware {
    # Set default path if not specified
    if (-not $MayhemPath) {
        $script:MayhemPath = $DefaultMayhemClonePath
        Write-Info "Using default firmware location: $MayhemPath"
    }

    $fetchArgs = @("--mayhem", $MayhemPath, "--fetch")
    if ($Release) {
        $fetchArgs += @("--release", $Release)
    }
    Invoke-BuildPpma $fetchArgs

    if ($LASTEXITCODE -ne 0) {
        Write-Error-Custom "Failed to download the firmware"
        exit 1
    }
}

function Test-AllDependencies {
    Write-Info "Checking build requirements..."
    Write-Host ""

    $missingDeps = @()

    # Check for ARM toolchain
    if (-not (Test-Dependency "arm-none-eabi-gcc" "ARM GCC Toolchain")) {
        $missingDeps += "arm-none-eabi-gcc"
        Write-Host ""
    }

    # Check for CMake
    if (-not (Test-Dependency "cmake" "CMake")) {
        $missingDeps += "cmake"
        Write-Host ""
    }

    # Check for Python
    $pythonFound = $false
    if (Test-Dependency "python" "Python" "--version") {
        $pythonFound = $true
    } elseif (Test-Dependency "python3" "Python3" "--version") {
        $pythonFound = $true
    }

    if (-not $pythonFound) {
        $missingDeps += "python"
        Write-Host ""
    }

    # Check for make
    if (-not (Test-Dependency "make" "GNU Make")) {
        $missingDeps += "make"
        Write-Host ""
    }

    if ($missingDeps.Count -gt 0) {
        Write-Error-Custom "Missing dependencies: $($missingDeps -join ', ')"
        Write-Host ""
        Write-Info "You can install them automatically with: .\build_portapack_app.ps1 -InstallDeps"
        Write-Host ""
        exit 1
    }

    Write-Host ""
    Write-Info "All requirements satisfied!"
    Write-Host ""
}

function Test-MayhemPath {
    # If download firmware was requested but no path set, it will be set by download function
    if (-not $MayhemPath) {
        if (-not $DownloadFirmware) {
            Write-Error-Custom "Mayhem firmware path not specified."
            Write-Info "Either use -MayhemPath to specify the path, or use -DownloadFirmware to download automatically."
            Write-Host ""
            Show-Usage
            exit 1
        } else {
            # Path will be set by Download-MayhemFirmware
            return
        }
    }

    if (-not (Test-Path $MayhemPath)) {
        Write-Error-Custom "Mayhem firmware directory not found: $MayhemPath"
        Write-Info "Use -DownloadFirmware to download it automatically"
        exit 1
    }

    $cmakePath = Join-Path $MayhemPath "CMakeLists.txt"
    if (-not (Test-Path $cmakePath)) {
        Write-Error-Custom "Invalid Mayhem firmware directory (CMakeLists.txt not found)"
        exit 1
    }

    Write-Info "Mayhem firmware found at: $MayhemPath"
    Write-Host ""
}

function Download-Libopencm3 {
    Write-Info "Downloading libopencm3 from HackRF repository..."

    $libopencm3Path = Join-Path $MayhemPath "hackrf\firmware\libopencm3"
    $hackrfRepo = "https://github.com/portapack-mayhem/hackrf.git"
    $hackrfCommit = "cf6815aaf9c4bb11c3ad3de97721c67ddf4fcb38"

    # Check if git is installed
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        Write-Error-Custom "Git is not installed. Please install git first."
        exit 1
    }

    # Create hackrf/firmware directory if it doesn't exist
    $hackrfFirmwarePath = Join-Path $MayhemPath "hackrf\firmware"
    New-Item -ItemType Directory -Force -Path $hackrfFirmwarePath | Out-Null

    # Clone the specific commit from HackRF repository into a temporary directory
    $tempDir = Join-Path $env:TEMP "hackrf-$(Get-Random)"
    New-Item -ItemType Directory -Force -Path $tempDir | Out-Null

    Write-Info "Cloning HackRF repository (this may take a moment)..."

    try {
        git clone $hackrfRepo "$tempDir\hackrf" --depth 1 --branch master 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) {
            Write-Warning-Custom "Failed to clone with --depth, trying full clone..."
            Remove-Item -Recurse -Force "$tempDir\hackrf" -ErrorAction SilentlyContinue
            git clone $hackrfRepo "$tempDir\hackrf" 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) {
                throw "Failed to clone HackRF repository"
            }
        }
    }
    catch {
        Write-Error-Custom "Failed to clone HackRF repository: $_"
        Remove-Item -Recurse -Force $tempDir -ErrorAction SilentlyContinue
        exit 1
    }

    Push-Location "$tempDir\hackrf"

    # Try to checkout the specific commit
    Write-Info "Checking out commit: $hackrfCommit"
    try {
        git checkout $hackrfCommit 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) {
            Write-Warning-Custom "Could not checkout specific commit, using latest version"
        }
    }
    catch {
        Write-Warning-Custom "Could not checkout specific commit, using latest version"
    }

    # Initialize libopencm3 submodule in the cloned repo
    Write-Info "Initializing libopencm3 submodule..."
    Push-Location "firmware"
    try {
        git submodule update --init libopencm3 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to initialize libopencm3 submodule"
        }
    }
    catch {
        Write-Error-Custom "Failed to initialize libopencm3 submodule: $_"
        Pop-Location
        Pop-Location
        Remove-Item -Recurse -Force $tempDir -ErrorAction SilentlyContinue
        exit 1
    }

    # Copy libopencm3 to the target location
    Write-Info "Copying libopencm3 to $libopencm3Path"
    Copy-Item -Recurse -Force "libopencm3" $libopencm3Path

    Pop-Location
    Pop-Location

    # Clean up temporary directory
    Remove-Item -Recurse -Force $tempDir -ErrorAction SilentlyContinue

    Write-Info "✓ libopencm3 downloaded successfully"
}

function Test-Submodules {
    Write-Info "Verifying git submodules are initialized..."

    # Check for critical submodules that must exist for successful build
    # Note: nvic.h is generated during build, so we check for source files instead
    $criticalPaths = @(
        "hackrf\firmware\libopencm3",
        "hackrf\firmware\libopencm3\include\libopencm3\lpc43xx",
        "hackrf\firmware\libopencm3\include\libopencm3\lpc43xx\m0\irq.yaml"
    )

    $missingSubmodules = $false

    foreach ($path in $criticalPaths) {
        $fullPath = Join-Path $MayhemPath $path
        if (-not (Test-Path $fullPath)) {
            Write-Info "Missing: $path"
            $missingSubmodules = $true
        }
    }

    # If libopencm3 is missing, try different approaches to get it
    if ($missingSubmodules) {
        Write-Host ""
        Write-Warning-Custom "libopencm3 is not present!"
        Write-Warning-Custom "This will cause compilation errors like:"
        Write-Warning-Custom "  fatal error: libopencm3/lpc43xx/m0/nvic.h: No such file or directory"
        Write-Host ""

        # If this is a git repository, try submodule init first
        $gitPath = Join-Path $MayhemPath ".git"
        if (Test-Path $gitPath) {
            Write-Info "Attempting to initialize git submodules..."

            Push-Location $MayhemPath
            try {
                git submodule update --init --recursive 2>&1 | Out-Null
                if ($LASTEXITCODE -eq 0) {
                    Write-Info "Submodules initialized successfully via git"

                    # Verify again
                    $missingSubmodules = $false
                    foreach ($path in $criticalPaths) {
                        $fullPath = Join-Path $MayhemPath $path
                        if (-not (Test-Path $fullPath)) {
                            $missingSubmodules = $true
                        }
                    }
                }
                else {
                    Write-Warning-Custom "Git submodule initialization failed"
                }
            }
            catch {
                Write-Warning-Custom "Git submodule initialization failed: $_"
            }
            Pop-Location
        }
        else {
            Write-Info "Mayhem firmware is not a git repository"
        }

        # If still missing, download from HackRF repository
        if ($missingSubmodules) {
            Write-Info "Downloading libopencm3 from HackRF repository..."
            Download-Libopencm3

            # Final verification
            foreach ($path in $criticalPaths) {
                $fullPath = Join-Path $MayhemPath $path
                if (-not (Test-Path $fullPath)) {
                    Write-Error-Custom "Still missing: $path after download"
                    exit 1
                }
            }
        }
    }

    Write-Info "✓ All required submodules are properly initialized"
    Write-Host ""
}

function Build-Libopencm3 {
    Write-Info "Building libopencm3 library..."

    $libopencm3Path = Join-Path $MayhemPath "hackrf\firmware\libopencm3"

    if (-not (Test-Path $libopencm3Path)) {
        Write-Error-Custom "libopencm3 directory not found: $libopencm3Path"
        Write-Error-Custom "Please run Test-Submodules first"
        exit 1
    }

    Push-Location $libopencm3Path

    try {
        # Check if already built
        $libFile = Join-Path $libopencm3Path "lib\libopencm3_lpc43xx.a"
        $nvicHeader = Join-Path $libopencm3Path "include\libopencm3\lpc43xx\m0\nvic.h"

        if ((Test-Path $libFile) -and (Test-Path $nvicHeader)) {
            Write-Info "libopencm3 already built, skipping..."
            Pop-Location
            return
        }

        Write-Info "Building libopencm3 for LPC43xx (this may take a few minutes)..."

        # Build libopencm3
        make TARGETS=lpc43xx 2>&1 | Out-Null

        if ($LASTEXITCODE -ne 0) {
            Write-Error-Custom "libopencm3 build failed"
            Pop-Location
            exit 1
        }

        # Verify the generated header exists
        if (-not (Test-Path $nvicHeader)) {
            Write-Error-Custom "nvic.h was not generated during libopencm3 build"
            Write-Error-Custom "This is unexpected - please check the build logs"
            Pop-Location
            exit 1
        }

        Write-Info "✓ libopencm3 built successfully"
    }
    finally {
        Pop-Location
    }
}

function Invoke-Clean {
    Write-Info "Cleaning build artifacts..."

    $buildDir = Join-Path $MayhemPath "build"
    if (Test-Path $buildDir) {
        Remove-Item -Recurse -Force $buildDir -ErrorAction SilentlyContinue
    }

    $externalDir = Join-Path $MayhemPath "firmware\application\external\mdk_predator"
    if (Test-Path $externalDir) {
        Remove-Item -Recurse -Force $externalDir -ErrorAction SilentlyContinue
    }

    Write-Info "Clean complete"
    Write-Host ""
}

function Invoke-Build {
    $buildArgs = @("--mayhem", $MayhemPath)
    if ($FirmwareVersion) {
        $buildArgs += @("--firmware-version", $FirmwareVersion)
    }
    Invoke-BuildPpma $buildArgs

    if ($LASTEXITCODE -ne 0) {
        Write-Error-Custom "Build failed"
        Write-Host ""
        Write-Host "If the build tools do not work on Windows, use Docker or WSL:"
        Write-Host "  .\docker-build.ps1"
        Write-Host "  wsl scripts/build_portapack_app_wsl.sh -i -d"
        Write-Host ""
        exit 1
    }
}

function Copy-Output {
    Write-Info "Copying built application..."

    # Try multiple possible locations for the .ppma file
    $possibleLocations = @(
        (Join-Path $MayhemPath "build\firmware\application\mdk_predator.ppma"),
        (Join-Path $MayhemPath "firmware\application\external\mdk_predator.ppma"),
        (Join-Path $MayhemPath "build\firmware\application\external\mdk_predator.ppma"),
        (Join-Path $MayhemPath "firmware\application\mdk_predator.ppma")
    )

    $appFile = $null
    foreach ($location in $possibleLocations) {
        if (Test-Path $location) {
            $appFile = $location
            Write-Info "Found application at: $appFile"
            break
        }
    }

    if (-not $appFile) {
        Write-Error-Custom "Built application not found in expected locations:"
        foreach ($location in $possibleLocations) {
            Write-Host "  - $location"
        }
        Write-Host ""
        Write-Warning-Custom "Check build logs for errors"
        Write-Host ""

        # Try to find any .ppma files
        Write-Info "Searching for .ppma files in build directory..."
        $foundFiles = Get-ChildItem -Path (Join-Path $MayhemPath "build") -Filter "*.ppma" -Recurse -ErrorAction SilentlyContinue
        if ($foundFiles) {
            Write-Info "Found .ppma files:"
            foreach ($file in $foundFiles) {
                Write-Host "  - $($file.FullName)"
            }
        }
        exit 1
    }

    # Create output directory
    if (-not (Test-Path $OutputDir)) {
        New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
    }

    # Copy application
    Copy-Item -Path $appFile -Destination $OutputDir -Force

    # Copy configuration
    $configFile = Join-Path $RootDir "mdk_predator.conf"
    if (Test-Path $configFile) {
        Copy-Item -Path $configFile -Destination $OutputDir -Force
    }

    # Create README
    $readmeContent = @"
MDK-Predator PortaPack Application
===================================

Files:
  - mdk_predator.ppma       Application binary
  - mdk_predator.conf       Configuration file

Installation:
  1. Format SD card as FAT32
  2. Create directory structure:
     /APPS/
     /MDK-PREDATOR/config/
  3. Copy mdk_predator.ppma to /APPS/
  4. Copy mdk_predator.conf to /MDK-PREDATOR/config/
  5. Insert SD card and launch from Apps menu

See DEPLOYMENT.md for detailed instructions.
"@

    $readmePath = Join-Path $OutputDir "README.txt"
    Set-Content -Path $readmePath -Value $readmeContent -Force

    Write-Host ""
    Write-Info "Application copied to: $OutputDir"
    Write-Info "  - mdk_predator.ppma"
    Write-Info "  - mdk_predator.conf"
    Write-Info "  - README.txt"
    Write-Host ""
}

function Show-BuildInfo {
    Write-Host ""
    Write-Host "MDK-Predator PortaPack Build Configuration" -ForegroundColor Cyan
    Write-Host "===========================================" -ForegroundColor Cyan
    Write-Host "MDK Root:     $RootDir"
    Write-Host "Mayhem Path:  $MayhemPath"
    Write-Host "Output Dir:   $OutputDir"
    Write-Host ""
}

# Main script execution
function Main {
    if ($Help) {
        Show-Usage
        exit 0
    }

    # Install dependencies if requested
    if ($InstallDeps) {
        Install-Dependencies
    }

    # Download firmware if requested
    if ($DownloadFirmware -or $Release) {
        Download-MayhemFirmware
    }

    # Show build info
    Show-BuildInfo

    # Verify Mayhem path
    Test-MayhemPath

    # Verify submodules are initialized
    Test-Submodules

    # Build libopencm3 first (generates nvic.h and other headers)
    Build-Libopencm3

    # Check dependencies
    Test-AllDependencies

    # Clean if requested
    if ($Clean) {
        Invoke-Clean
    }

    # Build process
    Invoke-Build
    Copy-Output

    # Success message
    Write-Host ""
    Write-Host "========================================" -ForegroundColor Green
    Write-Host "Build Successful!" -ForegroundColor Green
    Write-Host "========================================" -ForegroundColor Green
    Write-Host ""
    Write-Host "Application built: $(Join-Path $OutputDir "mdk_predator.ppma")"
    Write-Host ""
    Write-Host "Next steps:"
    Write-Host "  1. Copy mdk_predator.ppma to SD card /APPS/ directory"
    Write-Host "  2. Copy mdk_predator.conf to SD card /MDK-PREDATOR/config/"
    Write-Host "  3. Insert SD card into PortaPack"
    Write-Host "  4. Launch from Apps menu"
    Write-Host ""
    Write-Host "See docs/DEPLOYMENT.md for detailed installation instructions."
    Write-Host ""
}

# Run main function
Main
