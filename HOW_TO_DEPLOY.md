# How to Deploy MDK-Predator to PortaPack and Mayhem-MDK Module

This document provides a complete answer to: **"How do I get this app on my PortaPack and on the Mayhem-MDK module?"**

## TL;DR (Too Long; Didn't Read)

1. Build the package with `./docker-build.sh` (or `docker-build.ps1`)
2. Copy the `.ppfw.tar` file to `/FIRMWARE/` on the SD card
3. Insert SD card into PortaPack and install the file with Utilities > Flash Utility
4. After the restart, launch from the Utilities menu
5. Done! ✓

The package replaces the Mayhem firmware and the apps. The app works only with
the firmware from the same build, so copying only `mdk_predator.ppma` is not enough.

**Detailed instructions below...**

## Understanding the Components

Before we start, let's understand what you have:

### Your Hardware

```
┌─────────────────────┐
│   HackRF One       │  ← SDR transceiver (radio)
└──────────┬──────────┘
           │
┌──────────▼──────────┐
│  PortaPack H4M     │  ← Display and controls
└──────────┬──────────┘
           │
┌──────────▼──────────┐
│  Mayhem-MDK Module │  ← Enhanced capabilities addon
└─────────────────────┘
```

### The Software

- **Mayhem Firmware**: Operating system on PortaPack
- **MDK-Predator App**: Application that runs on Mayhem
- **File format**: `.ppma` (PortaPack Mayhem Application)

## Deployment Overview

MDK-Predator is an external app: it is stored on the SD card, but linked against
one exact firmware build. The build produces both as one package, which the
PortaPack installs from the SD card.

## Installing from the SD Card

### What You'll Need

- ✅ Your HackRF + PortaPack + Mayhem-MDK hardware
- ✅ MicroSD card (8GB or larger, formatted as FAT32)
- ✅ Computer with SD card reader
- ✅ The firmware package (`.ppfw.tar`) with MDK-Predator inside

### Step-by-Step Instructions

#### Step 1: Get the Package

Build it with Docker, see [DOCKER_QUICKSTART.md](DOCKER_QUICKSTART.md), or see
"Building from Source" below. Use a downloaded `.ppma` file only together with the
firmware package it was built with.

#### Step 2: Prepare Your SD Card

**A. Format SD Card (if needed)**

Your SD card must be FAT32 format:

**On Windows:**
```
1. Insert SD card
2. Open "This PC"
3. Right-click SD card
4. Select "Format..."
5. Choose "FAT32" as file system
6. Click "Start"
```

**On macOS:**
```
1. Insert SD card
2. Open "Disk Utility"
3. Select SD card
4. Click "Erase"
5. Format: "MS-DOS (FAT)"
6. Click "Erase"
```

**On Linux:**
```bash
# Find your SD card device (e.g., /dev/sdb1)
lsblk

# Format as FAT32 (CAUTION: Replace /dev/sdX with your device!)
sudo mkfs.vfat -F 32 /dev/sdX1
```

**B. Create Directory Structure**

On your SD card, create these folders:

```
SD_CARD/
├── FIRMWARE/                ← The firmware package goes here
├── MDK-PREDATOR/
│   ├── config/             ← Configuration files
│   ├── logs/               ← Log files (created automatically)
│   └── captures/           ← Captured data (created automatically)
```

You can create these folders:
- **Windows**: Right-click → New → Folder
- **macOS/Linux**: Use Finder/File Manager or `mkdir` command

#### Step 3: Copy Files to SD Card

**A. Copy the Package**

Copy the `.ppfw.tar` package to the `/FIRMWARE/` folder on your SD card.

Your SD card should now have:
```
SD_CARD/
└── FIRMWARE/
    └── mayhem_v3.0.0-mdk.ppfw.tar  ← Firmware package here
```

**B. Copy Configuration**

1. From the repository, find `mdk_predator.conf` file
2. Copy it to `/MDK-PREDATOR/config/` on SD card

Your SD card should now have:
```
SD_CARD/
├── FIRMWARE/
│   └── mayhem_v3.0.0-mdk.ppfw.tar
└── MDK-PREDATOR/
    └── config/
        └── mdk_predator.conf  ← Config file here
```

**Important**: Configuration file is optional. App will use defaults if not present.

#### Step 4: Install SD Card

1. **Safely eject** SD card from computer
   - Windows: Click "Safely Remove Hardware"
   - macOS: Drag to trash or click eject
   - Linux: Use `umount` or file manager eject

2. **Power off** your PortaPack

3. **Insert SD card** into PortaPack SD card slot

4. **Power on** your PortaPack

5. **Install the package**: open **Utilities** → **Flash Utility** and select the
   `.ppfw.tar` file. Keep the device powered until it has restarted.

#### Step 5: Launch the Application

1. Wait for PortaPack to fully boot (10-15 seconds)

2. Navigate to **Utilities** menu:
   - Use directional buttons/joystick
   - Find "Utilities" in main menu
   - Press Select/Enter

3. Find **MDK-Predator** in app list:
   - Scroll through available apps
   - Should see "MDK-Predator" with icon
   - Press Select/Enter to launch

4. Application will initialize:
   ```
   MDK-Predator Security Suite
   Mayhem-MDK Module

   Status: Initialized ✓
   ```

5. **Success!** You're now running MDK-Predator!

### Troubleshooting SD Card Method

**Problem**: App not visible in the Utilities menu

**Solutions**:
- Check that the version in the title bar starts with `v3.0.0-md`. If not, install the package from your build
- Verify SD card is FAT32 format
- Try removing and reinserting SD card
- Try different SD card

**Problem**: "Init Failed" on launch

**Solutions**:
- Verify HackRF is connected to PortaPack
- Check Mayhem-MDK module is properly seated
- Ensure adequate power (5V, 2A minimum)
- Delete config file and use defaults
- Restart device

## Building from Source (Detailed)

Docker is the easiest way ([DOCKER_QUICKSTART.md](DOCKER_QUICKSTART.md)). To build
without it you need arm-none-eabi-gcc 9.2.1 (9-2019-q4); newer versions can fail
to build the full firmware. For the steps by hand, see
[docs/DEPLOYMENT.md](docs/DEPLOYMENT.md).

### Install Build Tools

**Ubuntu/Debian:**
```bash
sudo apt-get update
sudo apt-get install gcc-arm-none-eabi cmake python3 git
```

**macOS:**
```bash
# Install Homebrew if not already installed
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

# Install tools
brew install gcc-arm-embedded cmake python3
```

**Windows:**
1. Download ARM toolchain from [ARM Developer](https://developer.arm.com/downloads/-/gnu-rm)
2. Install CMake from [cmake.org](https://cmake.org/download/)
3. Install Python from [python.org](https://www.python.org/downloads/)

### Build Process

```bash
# 1. Clone repositories
git clone --branch v3.0.0 https://github.com/portapack-mayhem/mayhem-firmware.git
git clone https://github.com/limbo111111/mdk-predator.git

# 2. Run build script
cd mdk-predator
./scripts/build_portapack_app.sh -m ../mayhem-firmware

# 3. Find built application
# Output location: build/portapack/ (install the .ppfw.tar package)
```

### Build Script Options

```bash
# Basic build
./scripts/build_portapack_app.sh -m /path/to/mayhem-firmware

# Clean build
./scripts/build_portapack_app.sh -m /path/to/mayhem-firmware -c

# Custom output directory
./scripts/build_portapack_app.sh -m /path/to/mayhem-firmware -o /custom/output

# Help
./scripts/build_portapack_app.sh --help
```

## Verification

After deployment, verify everything works:

### Basic Test

1. Launch MDK-Predator
2. Check status shows "Initialized"
3. Try navigating between modules
4. Exit and relaunch

### Module Test

Pick one module to test:

**WiFi Test:**
1. Select "WiFi Analysis"
2. Select "Network Scanner"
3. Should detect nearby networks

**Automotive Test:**
1. Select "Automotive Security"
2. Select "Key Fob Analyzer"
3. Should show ready to receive

### Full Test

See [INSTALLATION_CHECKLIST.md](docs/INSTALLATION_CHECKLIST.md) for comprehensive testing.

## Configuration

### Default Configuration

The app works out-of-the-box with safe defaults:
- Transmit: **DISABLED** (receive only)
- Default module: Automotive
- Standard gain settings
- Logging enabled

### Custom Configuration

Edit `/MDK-PREDATOR/config/mdk_predator.conf` on SD card:

```ini
[General]
default_module=automotive      # Starting module
enable_logging=true            # Enable logging

[Hardware]
sample_rate=2000000           # Sample rate (2 MS/s)
bandwidth=1750000             # Bandwidth (1.75 MHz)
lna_gain=8                    # LNA gain (0-40)
vga_gain=20                   # VGA gain (0-62)

[Security]
allow_transmit=false          # KEEP FALSE!
require_confirmation=true     # Confirm actions
log_all_activity=true        # Log everything

[Automotive]
default_frequency=433920000   # 433.92 MHz
```

## Updating

### Updating the Application

1. Download new version
2. Power off PortaPack
3. Remove SD card
4. Copy the new `.ppfw.tar` package to `/FIRMWARE/`
5. Reinsert SD card
6. Power on and install it with Utilities > Flash Utility

### Keeping Configuration

Your configuration in `/MDK-PREDATOR/config/` is preserved during updates.

## Uninstalling

### Remove from SD Card

1. Power off PortaPack
2. Remove SD card
3. Delete from computer:
   - `/APPS/mdk_predator.ppma`
   - The package in `/FIRMWARE/`
   - `/MDK-PREDATOR/` folder (optional, to keep logs/captures)
4. Reinsert SD card

The firmware from the package stays installed. To go back to official Mayhem,
install an official release together with its own apps.

## Getting Help

### Documentation

- **Quick Start**: [QUICKSTART.md](QUICKSTART.md)
- **Getting Started**: [GETTING_STARTED.md](GETTING_STARTED.md)
- **Full Deployment**: [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md)
- **User Guide**: [docs/USER_GUIDE.md](docs/USER_GUIDE.md)
- **Installation Checklist**: [docs/INSTALLATION_CHECKLIST.md](docs/INSTALLATION_CHECKLIST.md)

### Support

- **GitHub Issues**: https://github.com/limbo111111/mdk-predator/issues
- **Documentation**: See `/docs` directory in repository

### Log Files

Check logs for errors:
- Location: `/MDK-PREDATOR/logs/mdk_predator.log`
- View on computer after removing SD card

## Summary Checklist

- [ ] Built the `.ppfw.tar` package
- [ ] SD card formatted as FAT32
- [ ] Created `/FIRMWARE/` folder on SD card
- [ ] Copied the package to `/FIRMWARE/`
- [ ] Created `/MDK-PREDATOR/config/` folder
- [ ] Copied `mdk_predator.conf` (optional)
- [ ] Safely ejected SD card
- [ ] Inserted into PortaPack
- [ ] Powered on device
- [ ] Installed the package with Flash Utility
- [ ] Launched from Utilities menu
- [ ] Verified "Initialized" status
- [ ] Tested at least one module

## Safety Reminders

⚠️ **Before You Use MDK-Predator**

- ✅ Only test systems you own
- ✅ Get written authorization for security testing
- ✅ Transmit is disabled by default - keep it that way
- ✅ Follow all local RF regulations
- ❌ Never test unauthorized systems
- ❌ Never enable transmit without authorization

## Quick Reference

### File Locations on SD Card
```
/FIRMWARE/mayhem_v3.0.0-mdk.ppfw.tar ← Firmware package
/APPS/mdk_predator.ppma              ← Application (put there by the package)
/MDK-PREDATOR/config/mdk_predator.conf  ← Config
/MDK-PREDATOR/logs/                  ← Logs
/MDK-PREDATOR/captures/              ← Captured data
```

### Launch Path
```
PortaPack Main Menu
  → Utilities
    → MDK-Predator
      → [Application launches]
```

### Build Script
```bash
./scripts/build_portapack_app.sh -m /path/to/mayhem-firmware
```

## You're Ready!

You now know how to:
- ✓ Deploy MDK-Predator to PortaPack
- ✓ Deploy to Mayhem-MDK module
- ✓ Build from source if needed
- ✓ Configure the application
- ✓ Update and maintain

**Start your authorized security research with MDK-Predator!** 🚀

---

For more detailed information, see:
- [GETTING_STARTED.md](GETTING_STARTED.md) - Complete guide
- [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md) - Technical details
- [docs/USER_GUIDE.md](docs/USER_GUIDE.md) - Usage instructions
