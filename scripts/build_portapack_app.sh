#!/bin/bash
#
# MDK-Predator PortaPack Application Build Script
#
# This script helps integrate MDK-Predator with PortaPack Mayhem firmware
# and builds the application for deployment.
#

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Script directory
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MDK_ROOT="$(dirname "$SCRIPT_DIR")"

# Default paths
MAYHEM_PATH=""
OUTPUT_DIR="$MDK_ROOT/build/portapack"
DEFAULT_MAYHEM_CLONE_PATH="$MDK_ROOT/build/mayhem-firmware"

# Flags
INSTALL_DEPS=0
DOWNLOAD_FIRMWARE=0
MAYHEM_RELEASE=""
FIRMWARE_VERSION=""

# Compiler that Mayhem releases are built with, once --install-deps got it
export PATH="$MDK_ROOT/build/toolchain/gcc-arm-none-eabi-9-2019-q4-major/bin:$PATH"

# Functions
print_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

print_usage() {
    cat << EOF
Usage: $0 [OPTIONS]

Build MDK-Predator as a PortaPack Mayhem external application.

OPTIONS:
    -m, --mayhem PATH          Path to PortaPack Mayhem firmware source
    -o, --output PATH          Output directory for built application (default: build/portapack)
    -c, --clean                Clean before building
    -i, --install-deps         Install required dependencies (ARM toolchain, CMake, Python)
    -d, --download-firmware    Download the Mayhem firmware source
    -r, --release TAG          Mayhem release to download (default: latest stable)
    -f, --firmware-version V   Version shown on the device, if the source is not at a release
    -h, --help                 Show this help message

EXAMPLES:
    # Install dependencies and download firmware automatically
    $0 --install-deps --download-firmware

    # Build with Mayhem firmware at specific path
    $0 -m ~/portapack-mayhem

    # Install deps, download firmware, and build in one command
    $0 -i -d

    # Build for the release that is on the device
    $0 -i -d -r v3.0.0

    # Clean build
    $0 -m ~/portapack-mayhem -c

    # Custom output directory
    $0 -m ~/portapack-mayhem -o /tmp/mdk-build

REQUIREMENTS:
    - PortaPack Mayhem firmware source (can be auto-downloaded with -d)
    - ARM GCC 9.2.1, the compiler of the Mayhem releases (can be auto-installed with -i)
    - CMake 3.16+ (can be auto-installed with -i)
    - Python 3.7+ (can be auto-installed with -i)

EOF
}

install_dependencies() {
    print_info "Installing build dependencies..."

    # Detect OS
    if [ -f /etc/os-release ]; then
        . /etc/os-release
        OS=$ID
    else
        print_error "Cannot detect operating system"
        exit 1
    fi

    case $OS in
        ubuntu|debian)
            print_info "Detected Debian/Ubuntu system"
            print_info "Installing CMake, Python and build tools..."
            sudo apt-get update
            sudo apt-get install -y cmake python3 python3-pip python3-yaml git make dfu-util lz4
            ;;
        fedora|rhel|centos)
            print_info "Detected Red Hat based system"
            print_info "Installing CMake, Python and build tools..."
            sudo dnf install -y cmake python3 python3-pip python3-pyyaml git make dfu-util lz4
            ;;
        arch|manjaro)
            print_info "Detected Arch based system"
            print_info "Installing CMake, Python and build tools..."
            sudo pacman -S --noconfirm cmake python python-pip python-yaml git make dfu-util lz4
            ;;
        *)
            print_warning "Unsupported OS: $OS"
            print_info "Please install manually:"
            print_info "  - ARM GCC 9.2.1: python3 scripts/build_ppma.py --install-toolchain"
            print_info "  - CMake 3.16+"
            print_info "  - Python 3.7+"
            print_info "  - Git, Make, dfu-util, lz4"
            exit 1
            ;;
    esac

    python3 "$SCRIPT_DIR/build_ppma.py" --install-toolchain

    print_info "Dependencies installed successfully"
}

download_mayhem_firmware() {
    # Set default path if not specified
    if [ -z "$MAYHEM_PATH" ]; then
        MAYHEM_PATH="$DEFAULT_MAYHEM_CLONE_PATH"
        print_info "Using default firmware location: $MAYHEM_PATH"
    fi

    local args=(--mayhem "$MAYHEM_PATH" --fetch)
    if [ -n "$MAYHEM_RELEASE" ]; then
        args+=(--release "$MAYHEM_RELEASE")
    fi
    python3 "$SCRIPT_DIR/build_ppma.py" "${args[@]}"
}

check_requirements() {
    print_info "Checking build requirements..."

    local missing_deps=()

    # Check for arm-none-eabi-gcc
    if ! command -v arm-none-eabi-gcc &> /dev/null; then
        print_warning "ARM toolchain not found"
        missing_deps+=("arm-none-eabi-gcc")
    else
        print_info "ARM toolchain: $(arm-none-eabi-gcc --version | head -1)"
    fi

    # Check for cmake
    if ! command -v cmake &> /dev/null; then
        print_warning "CMake not found"
        missing_deps+=("cmake")
    else
        print_info "CMake: $(cmake --version | head -1)"
    fi

    # Check for python3
    if ! command -v python3 &> /dev/null; then
        print_warning "Python 3 not found"
        missing_deps+=("python3")
    else
        print_info "Python: $(python3 --version)"
    fi

    # Check for make
    if ! command -v make &> /dev/null; then
        print_warning "Make not found"
        missing_deps+=("make")
    else
        print_info "Make: $(make --version | head -1)"
    fi

    if [ ${#missing_deps[@]} -gt 0 ]; then
        print_error "Missing dependencies: ${missing_deps[*]}"
        echo ""
        print_info "You can install them automatically with: $0 --install-deps"
        echo ""
        exit 1
    fi

    print_info "All requirements satisfied"
}

verify_mayhem_path() {
    # If download firmware was requested but no path set, it will be set by download function
    if [ -z "$MAYHEM_PATH" ]; then
        if [ $DOWNLOAD_FIRMWARE -eq 0 ]; then
            print_error "Mayhem firmware path not specified."
            print_info "Either use -m to specify the path, or use -d to download automatically."
            print_usage
            exit 1
        else
            # Path will be set by download_mayhem_firmware
            return 0
        fi
    fi

    if [ ! -d "$MAYHEM_PATH" ]; then
        print_error "Mayhem firmware directory not found: $MAYHEM_PATH"
        print_info "Use -d or --download-firmware to download it automatically"
        exit 1
    fi

    if [ ! -f "$MAYHEM_PATH/CMakeLists.txt" ]; then
        print_error "Invalid Mayhem firmware directory (CMakeLists.txt not found)"
        exit 1
    fi

    print_info "Mayhem firmware found at: $MAYHEM_PATH"
}

download_libopencm3() {
    print_info "Downloading libopencm3 from HackRF repository..."

    local libopencm3_path="$MAYHEM_PATH/hackrf/firmware/libopencm3"
    local hackrf_repo="https://github.com/portapack-mayhem/hackrf.git"
    local hackrf_commit="cf6815aaf9c4bb11c3ad3de97721c67ddf4fcb38"

    # Check if git is installed
    if ! command -v git &> /dev/null; then
        print_error "Git is not installed. Please install git first."
        exit 1
    fi

    # Create hackrf/firmware directory if it doesn't exist
    mkdir -p "$MAYHEM_PATH/hackrf/firmware"

    # Clone the specific commit from HackRF repository into a temporary directory
    local temp_dir=$(mktemp -d)
    print_info "Cloning HackRF repository (this may take a moment)..."

    if ! git clone "$hackrf_repo" "$temp_dir/hackrf" --depth 1 --branch master 2>&1; then
        print_warning "Failed to clone with --depth, trying full clone..."
        rm -rf "$temp_dir/hackrf"
        if ! git clone "$hackrf_repo" "$temp_dir/hackrf"; then
            print_error "Failed to clone HackRF repository"
            rm -rf "$temp_dir"
            exit 1
        fi
    fi

    cd "$temp_dir/hackrf"

    # Try to checkout the specific commit
    print_info "Checking out commit: $hackrf_commit"
    if ! git checkout "$hackrf_commit" 2>&1; then
        print_warning "Could not checkout specific commit, using latest version"
    fi

    # Initialize libopencm3 submodule in the cloned repo
    print_info "Initializing libopencm3 submodule..."
    cd firmware
    if ! git submodule update --init libopencm3; then
        print_error "Failed to initialize libopencm3 submodule"
        cd - > /dev/null
        rm -rf "$temp_dir"
        exit 1
    fi

    # Copy libopencm3 to the target location
    print_info "Copying libopencm3 to $libopencm3_path"
    cp -r libopencm3 "$libopencm3_path"

    cd - > /dev/null

    # Clean up temporary directory
    rm -rf "$temp_dir"

    print_info "✓ libopencm3 downloaded successfully"
}

verify_submodules() {
    print_info "Verifying git submodules are initialized..."

    # Check for critical submodules that must exist for successful build
    # Note: nvic.h is generated during build, so we check for source files instead
    local critical_paths=(
        "hackrf/firmware/libopencm3"
        "hackrf/firmware/libopencm3/include/libopencm3/lpc43xx"
        "hackrf/firmware/libopencm3/include/libopencm3/lpc43xx/m0/irq.yaml"
    )

    local missing_submodules=0

    for path in "${critical_paths[@]}"; do
        if [ ! -e "$MAYHEM_PATH/$path" ]; then
            print_info "Missing: $path"
            missing_submodules=1
        fi
    done

    # If libopencm3 is missing, try different approaches to get it
    if [ $missing_submodules -eq 1 ]; then
        echo ""
        print_warning "libopencm3 is not present!"
        print_warning "This will cause compilation errors like:"
        print_warning "  fatal error: libopencm3/lpc43xx/m0/nvic.h: No such file or directory"
        echo ""

        # If this is a git repository, try submodule init first
        if [ -d "$MAYHEM_PATH/.git" ]; then
            print_info "Attempting to initialize git submodules..."
            cd "$MAYHEM_PATH"
            if git submodule update --init --recursive 2>&1; then
                cd - > /dev/null
                print_info "Submodules initialized successfully via git"

                # Verify again
                missing_submodules=0
                for path in "${critical_paths[@]}"; do
                    if [ ! -e "$MAYHEM_PATH/$path" ]; then
                        missing_submodules=1
                    fi
                done
            else
                cd - > /dev/null
                print_warning "Git submodule initialization failed"
            fi
        else
            print_info "Mayhem firmware is not a git repository"
        fi

        # If still missing, download from HackRF repository
        if [ $missing_submodules -eq 1 ]; then
            print_info "Downloading libopencm3 from HackRF repository..."
            download_libopencm3

            # Final verification
            for path in "${critical_paths[@]}"; do
                if [ ! -e "$MAYHEM_PATH/$path" ]; then
                    print_error "Still missing: $path after download"
                    exit 1
                fi
            done
        fi
    fi

    print_info "✓ All required submodules are properly initialized"
}

build_libopencm3() {
    print_info "Building libopencm3 library..."

    local libopencm3_path="$MAYHEM_PATH/hackrf/firmware/libopencm3"

    if [ ! -d "$libopencm3_path" ]; then
        print_error "libopencm3 directory not found: $libopencm3_path"
        print_error "Please run verify_submodules first"
        exit 1
    fi

    cd "$libopencm3_path"

    # Check if already built
    if [ -f "lib/libopencm3_lpc43xx.a" ] && [ -f "include/libopencm3/lpc43xx/m0/nvic.h" ]; then
        print_info "libopencm3 already built, skipping..."
        cd "$MDK_ROOT"
        return 0
    fi

    print_info "Building libopencm3 for LPC43xx (this may take a few minutes)..."

    # Build libopencm3
    if ! make TARGETS=lpc43xx 2>&1; then
        print_error "libopencm3 build failed"
        cd "$MDK_ROOT"
        exit 1
    fi

    # Verify the generated header exists
    if [ ! -f "include/libopencm3/lpc43xx/m0/nvic.h" ]; then
        print_error "nvic.h was not generated during libopencm3 build"
        print_error "This is unexpected - please check the build logs"
        cd "$MDK_ROOT"
        exit 1
    fi

    print_info "✓ libopencm3 built successfully"
    cd "$MDK_ROOT"
}

build_application() {
    local args=(--mayhem "$MAYHEM_PATH")
    if [ -n "$FIRMWARE_VERSION" ]; then
        args+=(--firmware-version "$FIRMWARE_VERSION")
    fi
    if ! python3 "$SCRIPT_DIR/build_ppma.py" "${args[@]}"; then
        print_error "Build failed"
        exit 1
    fi
}

copy_output() {
    print_info "Copying built application..."

    local app_file="$MAYHEM_PATH/build/firmware/application/mdk_predator.ppma"

    if [ ! -f "$app_file" ]; then
        print_error "Built application not found: $app_file"
        exit 1
    fi

    # Create output directory
    mkdir -p "$OUTPUT_DIR"

    # Copy application
    cp "$app_file" "$OUTPUT_DIR/"

    # Copy configuration
    cp "$MDK_ROOT/mdk_predator.conf" "$OUTPUT_DIR/"

    # Create README
    cat > "$OUTPUT_DIR/README.txt" << EOF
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
EOF

    print_info "Application copied to: $OUTPUT_DIR"
    print_info "  - mdk_predator.ppma"
    print_info "  - mdk_predator.conf"
    print_info "  - README.txt"
}

clean_build() {
    print_info "Cleaning build artifacts..."

    if [ -d "$MAYHEM_PATH/build" ]; then
        rm -rf "$MAYHEM_PATH/build"
    fi

    if [ -d "$MAYHEM_PATH/firmware/application/external/mdk_predator" ]; then
        rm -rf "$MAYHEM_PATH/firmware/application/external/mdk_predator"
    fi

    print_info "Clean complete"
}

main() {
    local do_clean=0

    # Parse arguments
    while [[ $# -gt 0 ]]; do
        case $1 in
            -m|--mayhem)
                MAYHEM_PATH="$2"
                shift 2
                ;;
            -o|--output)
                OUTPUT_DIR="$2"
                shift 2
                ;;
            -c|--clean)
                do_clean=1
                shift
                ;;
            -i|--install-deps)
                INSTALL_DEPS=1
                shift
                ;;
            -r|--release)
                MAYHEM_RELEASE="$2"
                DOWNLOAD_FIRMWARE=1
                shift 2
                ;;
            -f|--firmware-version)
                FIRMWARE_VERSION="$2"
                shift 2
                ;;
            -d|--download-firmware)
                DOWNLOAD_FIRMWARE=1
                shift
                ;;
            -h|--help)
                print_usage
                exit 0
                ;;
            *)
                print_error "Unknown option: $1"
                print_usage
                exit 1
                ;;
        esac
    done

    # Install dependencies if requested
    if [ $INSTALL_DEPS -eq 1 ]; then
        install_dependencies
    fi

    # Download firmware if requested
    if [ $DOWNLOAD_FIRMWARE -eq 1 ]; then
        download_mayhem_firmware
    fi

    # Verify paths
    verify_mayhem_path

    # Verify submodules are initialized
    verify_submodules

    # Build libopencm3 first (generates nvic.h and other headers)
    build_libopencm3

    # Check requirements
    check_requirements

    # Clean if requested
    if [ $do_clean -eq 1 ]; then
        clean_build
    fi

    # Build process
    build_application
    copy_output

    # Success message
    echo ""
    echo -e "${GREEN}========================================${NC}"
    echo -e "${GREEN}Build Successful!${NC}"
    echo -e "${GREEN}========================================${NC}"
    echo ""
    echo "Application built: $OUTPUT_DIR/mdk_predator.ppma"
    echo ""
    echo "Next steps:"
    echo "  1. Copy mdk_predator.ppma to SD card /APPS/ directory"
    echo "  2. Copy mdk_predator.conf to SD card /MDK-PREDATOR/config/"
    echo "  3. Insert SD card into PortaPack"
    echo "  4. Launch from Apps menu"
    echo ""
    echo "See docs/DEPLOYMENT.md for detailed installation instructions."
    echo ""
}

# Run main function
main "$@"
