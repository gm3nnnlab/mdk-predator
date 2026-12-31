# MDK-Predator PortaPack Application

This directory contains the PortaPack Mayhem application wrapper for MDK-Predator.

## Files

- **main.cpp** - External app entry point (required by Mayhem firmware)
- **mdk_predator_app.cpp** - Main application implementation
- **mdk_predator_app.hpp** - Application header with UI definitions
- **mdk_predator_core.cpp / .hpp** - Compiles the C library inside the app's namespace, so that Mayhem links it into the `.ppma`
- **UI_THEME.hpp** - App colors
- **manifest.json** - Application metadata for PortaPack
- **app_build.mk** - Build configuration for PortaPack integration (legacy)
- **README.md** - This file

## Building the Application

### Automatic Build (Recommended)

Use the provided build scripts which handle all integration automatically:

```bash
# Linux/macOS
./scripts/build_portapack_app.sh --install-deps --download-firmware

# Windows PowerShell
.\scripts\build_portapack_app.ps1 -InstallDeps -DownloadFirmware

# WSL Debian/Ubuntu
./scripts/build_portapack_app_wsl.sh --install-deps --download-firmware
```

The scripts call `scripts/build_ppma.py`, which will:
1. Get the Mayhem release source, if asked (latest stable, or the one given with `--release`)
2. Build that firmware **without** MDK-Predator, with the compiler Mayhem uses (ARM GCC 9.2.1)
3. Compile the app and link it against the function addresses of that firmware
4. Check that every address the app uses belongs to the right firmware function
5. Write `mdk_predator.ppma`

The `.ppma` runs only on the Mayhem release it was built for, on a HackRF with PortaPack (not PortaRF or HackRF Pro). Check the version on the device and give that release, for example:

```bash
./scripts/build_portapack_app.sh --install-deps --release v3.0.0
```

Nightly builds work too: `--release nightly-tag-2026-12-31`.

Do not add the app to Mayhem's `external.cmake`. Building it as part of the firmware moves the firmware functions, and the resulting `.ppma` then crashes on a released firmware.

### Running the Build Tool Directly

```bash
python3 scripts/build_ppma.py --install-toolchain
python3 scripts/build_ppma.py --mayhem build/mayhem-firmware --fetch --release v3.0.0
python3 scripts/build_ppma.py --mayhem build/mayhem-firmware
```

### Output

The build process will generate:
- `build/firmware/application/mdk_predator.ppma` - PortaPack Mayhem Application file
- Ready to copy to SD card

## Features

The application provides a complete UI for all MDK-Predator modules.

**Demo data:** the modules print built-in sample results and do not read the radio yet. Every module screen shows "DEMO: sample results only", and each result ends with "DEMO: sample data, not real".

### Main Menu
- Automotive Security
- WiFi Analysis
- Bluetooth Analysis
- SubGHz RF
- Crypto Analysis
- Real-time status display
- Interactive console output

### Automotive Module
- **Key Fob Analyzer** (315/433.92/868/915 MHz)
  - Start/Stop capture toggle
  - Real-time signal count display
  - Frequency and bandwidth information
  - Detailed signal capture log
- **Rolling Code Tester** (KeeLoq, HCS301)
  - Pattern analysis with detailed output
  - Code sequence display
  - Replay protection detection

### WiFi Module
- **Network Scanner**
  - Start/Stop scan toggle
  - Networks found counter
  - SSID, channel, signal strength display
  - Security protocol identification
- **Security Analysis**
  - Protocol strength assessment
  - Vulnerability detection

### Bluetooth Module
- **Device Scanner** (Classic + BLE)
  - Start/Stop scan toggle
  - Devices found counter
  - Device name, type, and signal strength
  - MAC address display
- **Service Enumeration**
  - GATT service discovery
  - Characteristic listing

### SubGHz Module
- **Spectrum Scanner** (300-928 MHz)
  - Start/Stop scan toggle
  - Frequency range display
  - Signal activity visualization
  - Power level measurements
- **Signal Capture**
  - Real-time capture with details
  - Pulse count and duration
  - Signal counter tracking
- **Protocol Decoder**
  - ASK/OOK protocol support
  - Pulse width analysis

### Crypto Module
- **Algorithm Identifier**
  - Block cipher detection
  - Key schedule analysis
  - Algorithm type display
- **Entropy Analysis**
  - Randomness quality testing
  - Chi-square statistical tests
  - Bits per byte measurement
  - Quality rating

## Usage

1. Copy `mdk_predator.ppma` to your SD card in the `/APPS` directory
2. Insert SD card into PortaPack
3. Navigate to Apps menu on PortaPack
4. Select "MDK-Predator"
5. Choose desired security module

## Safety

⚠️ **Important**:
- Transmission is disabled by default
- Only for authorized security research
- Comply with local RF regulations
- Never test unauthorized systems

## Support

For issues or questions:
- GitHub: https://github.com/limbo111111/mdk-predator
- Documentation: See main README.md
