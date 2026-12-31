# Address Verification

A `.ppma` calls firmware functions by address, so it must be linked against the exact firmware on the device. `scripts/build_ppma.py` checks this at the end of every build:

- every call into the firmware goes to the function with that name
- every pointer to firmware data or code matches a symbol of the firmware
- nothing is missing, and the app fits into the memory the loader has for it

If a check fails, no `.ppma` is written.

The earlier check, which looked for copied files and an entry in `external.cmake`, is gone: the app is no longer copied into the Mayhem source.

## Error Messages

| Message | What to do |
|---------|------------|
| `this Mayhem source is not at a release` | Check out the release on the device (`--release v3.0.0`), or give `--firmware-version` |
| `Mayhem releases are built with ARM GCC 9.2.1` | Run `python3 scripts/build_ppma.py --install-toolchain` |
| `undefined reference to ...` | The app uses a function this release does not have |
| `is not an address of this firmware` | Delete the Mayhem `build` folder and build again |
