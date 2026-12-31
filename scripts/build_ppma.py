#!/usr/bin/env python3
"""Build mdk_predator.ppma so that it runs on an unmodified Mayhem firmware.

A .ppma calls firmware functions by address. Building the app as part of the
firmware moves those functions, so the result only runs on that one private
firmware build. This script builds the firmware without the app and then links
the app against the addresses of that build.

Two more things have to match the firmware on the device:
  - the version string, which the loader checks before it runs an app
  - the compiler, because another one lays the firmware out differently
"""

import argparse
import hashlib
import json
import os
import platform
import re
import shlex
import shutil
import struct
import subprocess
import sys
import tarfile
import urllib.request
import zipfile

APP = "mdk_predator"
MDK_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCES = ["main.cpp", "mdk_predator_app.cpp", "mdk_predator_core.cpp"]
MAYHEM_URL = "https://github.com/portapack-mayhem/mayhem-firmware.git"

GCC_VERSION = "9.2.1"
TOOLCHAIN_NAME = "gcc-arm-none-eabi-9-2019-q4-major"
TOOLCHAIN_DIR = os.path.join(MDK_ROOT, "build", "toolchain")
TOOLCHAIN_URL = "https://developer.arm.com/-/media/Files/downloads/gnu-rm/9-2019q4/"
TOOLCHAINS = {
    ("Linux", "x86_64"): ("x86_64-linux.tar.bz2", "bcd840f839d5bf49279638e9f67890b2ef3a7c9c7a9b25271e83ec4ff41d177a"),
    ("Linux", "aarch64"): ("aarch64-linux.tar.bz2", "1f5b9309006737950b2218250e6bb392e2d68d4f1a764fe66be96e2a78888d83"),
    ("Darwin", "any"): ("mac.tar.bz2", "1249f860d4155d9c3ba8f30c19e7a88c5047923cea17e0d08e633f12408f01f0"),
    ("Windows", "any"): ("win32.zip", "e4c964add8d0fdcc6b14f323e277a0946456082a84a1cc560da265b357762b62"),
}

# The app is linked at an unused address and moved to RUN_ADDRESS afterwards,
# the same way Mayhem's own export_external_apps.py does it.
LINK_ADDRESS = 0xADB00000
RUN_ADDRESS = 0x10080000
DEFAULT_CODE_SIZE = 40 * 1024
SECTION = ".external_app_" + APP

LINKER_SCRIPT = """SECTIONS {
  %s 0x%X : ALIGN(4) SUBALIGN(4) {
    KEEP(*(.external_app.app_%s.application_information));
    *(.text .text.* .rodata .rodata.* .data .data.* .bss .bss.* COMMON)
    *(*ui*external_app*%s*)
  }
  /DISCARD/ : { *(.ARM.exidx*) *(.ARM.extab*) *(.init_array*) }
}
""" % (SECTION, LINK_ADDRESS, APP, APP)

POSITION_INDEPENDENT = re.compile(r"R_ARM_(NONE|V4BX|REL32|THM_(CALL|JUMP\d+|PC\d+))$")


class BuildError(Exception):
    pass


def info(message):
    print("[INFO] " + message, flush=True)


def warn(message):
    print("[WARN] " + message, flush=True)


def run(command, **kwargs):
    try:
        result = subprocess.run(command, **kwargs)
    except OSError as error:
        raise BuildError("cannot run {}: {}".format(command[0], error))
    if result.returncode != 0:
        raise BuildError("command failed: " + " ".join(command[:4]))
    return result


def output_of(command, **kwargs):
    return run(command, stdout=subprocess.PIPE, universal_newlines=True, **kwargs).stdout


# Mayhem source -------------------------------------------------------------

def without_registration(cmake_text):
    """external.cmake without the lines older versions of our scripts added."""
    ours = re.compile(r"external/mdk_predator/|^\s*#?\s*mdk_predator\s*$")
    return "".join(line for line in cmake_text.splitlines(True) if not ours.search(line))


def restore_firmware_source(mayhem):
    external = os.path.join(mayhem, "firmware", "application", "external")
    path = os.path.join(external, "external.cmake")
    if not os.path.isfile(path):
        raise BuildError("not a supported Mayhem source tree, missing " + path)
    with open(path, encoding="utf-8", newline="") as f:
        before = f.read()
    after = without_registration(before)
    if after != before:
        with open(path, "w", encoding="utf-8", newline="") as f:
            f.write(after)
        info("Removed the old MDK-Predator registration from external.cmake")
    # Mayhem stops on an app folder that is not registered
    copy = os.path.join(external, APP)
    if os.path.isdir(copy):
        moved, number = os.path.join(mayhem, APP + ".old"), 1
        while os.path.exists(moved):
            number += 1
            moved = os.path.join(mayhem, "{}.old{}".format(APP, number))
        shutil.move(copy, moved)
        info("Moved the old copy of MDK-Predator to " + moved)


def latest_stable(ls_remote_text):
    versions = [tuple(map(int, m)) for m in
                re.findall(r"refs/tags/v(\d+)\.(\d+)\.(\d+)$", ls_remote_text, re.MULTILINE)]
    if not versions:
        raise BuildError("no stable Mayhem release found")
    return "v{}.{}.{}".format(*max(versions))


def fetch_firmware(mayhem, ref):
    if not ref:
        ref = latest_stable(output_of(["git", "ls-remote", "--tags", MAYHEM_URL]))
    info("Getting Mayhem {}".format(ref))
    if os.path.isdir(os.path.join(mayhem, ".git")):
        restore_firmware_source(mayhem)
        run(["git", "-C", mayhem, "fetch", "--depth", "1", MAYHEM_URL,
             "+refs/tags/{0}:refs/tags/{0}".format(ref)])
        run(["git", "-C", mayhem, "-c", "advice.detachedHead=false", "checkout", ref])
    elif os.path.isdir(mayhem) and os.listdir(mayhem):
        raise BuildError(mayhem + " exists but is not a git repository")
    else:
        run(["git", "-c", "advice.detachedHead=false", "clone", "--depth", "1", "--branch", ref,
             MAYHEM_URL, mayhem])
    run(["git", "-C", mayhem, "submodule", "update", "--init", "--recursive"])


def version_for_tags(tags):
    """The version string Mayhem's release workflows build these tags with."""
    for tag in tags:
        if re.match(r"v\d+\.\d+\.\d+$", tag):
            return tag
    for tag in tags:
        match = re.match(r"nightly-tag-\d\d(\d\d)-(\d\d)-(\d\d)$", tag)
        if match:
            return "n_" + "".join(match.groups())
    return None


def firmware_version(mayhem, requested):
    if requested:
        return requested
    try:
        tags = output_of(["git", "-C", mayhem, "tag", "--points-at", "HEAD"],
                         stderr=subprocess.DEVNULL).split()
    except BuildError:
        tags = []
    version = version_for_tags(tags)
    if version:
        return version
    raise BuildError(
        "this Mayhem source is not at a release, so the .ppma would not run on a released firmware.\n"
        "        Check out the release that is on your device (for example v3.0.0),\n"
        "        or give the version shown on the device with --firmware-version.")


# Compiler ------------------------------------------------------------------

def install_toolchain():
    target = os.path.join(TOOLCHAIN_DIR, TOOLCHAIN_NAME)
    if os.path.isdir(target):
        info("ARM GCC {} is already installed".format(GCC_VERSION))
        return
    system, machine = platform.system(), platform.machine().lower()
    machine = {"amd64": "x86_64", "arm64": "aarch64"}.get(machine, machine)
    package = TOOLCHAINS.get((system, machine)) or TOOLCHAINS.get((system, "any"))
    if not package:
        raise BuildError("no ARM GCC {} package for {} {}".format(GCC_VERSION, system, machine))
    name, sha256 = package
    os.makedirs(TOOLCHAIN_DIR, exist_ok=True)
    archive = os.path.join(TOOLCHAIN_DIR, name)
    info("Downloading ARM GCC {} (about 120 MB)...".format(GCC_VERSION))
    digest = hashlib.sha256()
    try:
        with urllib.request.urlopen(TOOLCHAIN_URL + TOOLCHAIN_NAME + "-" + name) as source, \
                open(archive, "wb") as f:
            for block in iter(lambda: source.read(1 << 20), b""):
                digest.update(block)
                f.write(block)
    except OSError as error:
        raise BuildError("download failed: {}".format(error))
    if digest.hexdigest() != sha256:
        os.remove(archive)
        raise BuildError("the downloaded ARM GCC package is damaged, try again")
    # Unpack beside the target, so an interrupted run does not look complete
    partial = target + ".partial"
    shutil.rmtree(partial, ignore_errors=True)
    if name.endswith(".zip"):
        # The Windows package has no top folder
        with zipfile.ZipFile(archive) as z:
            z.extractall(partial)
        unpacked = partial
    else:
        with tarfile.open(archive) as t:
            t.extractall(partial)
        unpacked = os.path.join(partial, TOOLCHAIN_NAME)
    os.rename(unpacked, target)
    shutil.rmtree(partial, ignore_errors=True)
    os.remove(archive)
    info("Installed to " + target)


def compiler_version():
    if not shutil.which("arm-none-eabi-gcc"):
        return "not installed"
    return output_of(["arm-none-eabi-gcc", "--version"]).splitlines()[0]


def use_toolchain():
    # What is in PATH goes first: in Docker, build/toolchain belongs to the host
    bundled = os.path.join(TOOLCHAIN_DIR, TOOLCHAIN_NAME, "bin")
    if GCC_VERSION not in compiler_version() and os.path.isdir(bundled):
        os.environ["PATH"] = bundled + os.pathsep + os.environ["PATH"]
    first_line = compiler_version()
    if GCC_VERSION not in first_line:
        raise BuildError(
            "Mayhem releases are built with ARM GCC {}, but yours is: {}\n"
            "        Another compiler puts firmware functions at other addresses, so the .ppma would crash.\n"
            "        Install the right one with: python3 scripts/build_ppma.py --install-toolchain"
            .format(GCC_VERSION, first_line))


# Firmware ------------------------------------------------------------------

def build_firmware(mayhem, version, generator, jobs):
    build_dir = os.path.join(mayhem, "build")
    os.makedirs(build_dir, exist_ok=True)
    env = dict(os.environ, VERSION_STRING=version)
    configure = ["cmake", "..", "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON"]
    cache = os.path.join(build_dir, "CMakeCache.txt")
    cached = os.path.exists(cache)
    if cached and generator:
        with open(cache, encoding="utf-8") as f:
            if "CMAKE_GENERATOR:INTERNAL={}\n".format(generator) not in f.read():
                # CMake refuses to switch the generator of a configured folder
                os.remove(cache)
                shutil.rmtree(os.path.join(build_dir, "CMakeFiles"), ignore_errors=True)
    if generator:
        generators = [generator]
    elif os.name == "nt" and not cached:
        generators = ["MinGW Makefiles", "Unix Makefiles", "Ninja"]
    else:
        generators = [None]
    for number, name in enumerate(generators, 1):
        info("Configuring Mayhem {}...".format(version))
        try:
            run(configure + (["-G", name] if name else []), cwd=build_dir, env=env)
            break
        except BuildError:
            if number == len(generators):
                raise BuildError("CMake configuration failed")
            warn("Generator {} does not work here, trying the next one".format(name))
            if os.path.exists(cache):
                os.remove(cache)

    info("Building the firmware without MDK-Predator. The first time takes a while...")
    run(["cmake", "--build", ".", "--target", "application", "--parallel", str(jobs)],
        cwd=build_dir, env=env)
    return build_dir


# App -----------------------------------------------------------------------

def split_command(command, windows):
    if windows:
        # shlex would swallow the separators of Windows paths
        command = re.sub(r'\\(?!")', "/", command)
    return shlex.split(command)


def app_compile_command(entries, source, obj, windows=False):
    """Compile command for one app source, taken from another external app."""
    model = None
    for entry in entries:
        path = entry["file"].replace("\\", "/")
        if re.search(r"/application/external/\w+/main\.cpp$", path):
            model = entry
            break
    if model is None:
        raise BuildError("Mayhem has no external apps to take the compiler flags from")
    args = model.get("arguments") or split_command(model["command"], windows)
    original = model["file"].replace("\\", "/")
    result, skip = [], False
    for arg in args:
        if skip:
            skip = False
        elif arg in ("-o", "-c", "-MT", "-MF", "-MQ"):
            skip = arg != "-c"
        elif arg != "-MD" and arg.replace("\\", "/") != original:
            result.append(arg)
    includes = ["-I" + os.path.join(MDK_ROOT, d) for d in ("app", "include", "")]
    return result[:1] + includes + result[1:] + ["-c", source, "-o", obj], model["directory"]


def parse_nm(text):
    symbols = {}
    for line in text.splitlines():
        fields = line.split()
        if len(fields) == 3:
            symbols.setdefault(fields[2], []).append((int(fields[0], 16), fields[1]))
    return symbols


def parse_relocations(text, section):
    """[(address, type, symbol value, symbol name)] of one section, from readelf -rW."""
    entries, wanted = [], False
    for line in text.splitlines():
        if line.startswith("Relocation section"):
            wanted = re.search(r"'\.rela?" + re.escape(section) + "'", line) is not None
            continue
        fields = line.split()
        if wanted and len(fields) >= 3 and fields[2].startswith("R_ARM"):
            value = int(fields[3], 16) if len(fields) > 3 else 0
            entries.append((int(fields[0], 16), fields[2], value,
                            fields[4] if len(fields) > 4 else ""))
    return entries


def make_image(raw, relocations, firmware):
    """Relocate the linked section to where the loader puts it and add the checksum.

    Every address that leaves the app has to be a symbol of the firmware.
    """
    image = bytearray(raw)
    image += b"\0" * (-len(image) % 4)
    end = LINK_ADDRESS + len(image)
    for address, kind, symbol, name in relocations:
        if POSITION_INDEPENDENT.match(kind):
            continue
        offset = address - LINK_ADDRESS
        if kind != "R_ARM_ABS32" or not 0 <= offset <= len(image) - 4:
            raise BuildError("cannot relocate {} at 0x{:X} ({})".format(kind, address, name))
        value = struct.unpack_from("<I", image, offset)[0]
        if LINK_ADDRESS <= value <= end:
            struct.pack_into("<I", image, offset, value - LINK_ADDRESS + RUN_ADDRESS)
        elif not any(symbol & ~1 == known & ~1 for known, _ in firmware.get(name, [])):
            raise BuildError("{} at 0x{:X} is not an address of this firmware".format(name, value))
    struct.pack_into("<I", image, 0, RUN_ADDRESS)
    total = sum(struct.unpack("<{}I".format(len(image) // 4), image))
    return bytes(image) + struct.pack("<I", -total & 0xFFFFFFFF)


def check_veneers(raw, app_symbols, firmware):
    """Calls into the firmware go through veneers that hold the address at +12."""
    count = 0
    for name, places in app_symbols.items():
        if not name.endswith("_veneer"):
            continue
        for address, _ in places:
            target = struct.unpack_from("<I", raw, address - LINK_ADDRESS + 12)[0]
            function = name[2:-len("_veneer")]
            if target not in [known | 1 for known, _ in firmware.get(function, [])]:
                raise BuildError("call to {} goes to 0x{:X}, which is not that function"
                                 .format(function, target))
            count += 1
    return count


def link_app(build_dir):
    work = os.path.join(build_dir, APP)
    os.makedirs(work, exist_ok=True)
    firmware_dir = os.path.join(build_dir, "firmware", "application")
    with open(os.path.join(build_dir, "compile_commands.json"), encoding="utf-8") as f:
        entries = json.load(f)

    objects, code_size = [], DEFAULT_CODE_SIZE
    for source in SOURCES:
        obj = os.path.join(work, source + ".obj")
        command, directory = app_compile_command(
            entries, os.path.join(MDK_ROOT, "app", source), obj, os.name == "nt")
        for arg in command:
            if arg.startswith("-DPORTAPACK_M4_CODE_SIZE="):
                code_size = int(arg.split("=")[1], 0)
        info("Compiling " + source)
        run(command, cwd=directory)
        objects.append(obj)

    # Other external apps are not in memory while ours runs, so their symbols go
    symbols = os.path.join(work, "firmware_symbols.elf")
    # (objcopy warns about every segment this empties, hence stderr)
    run(["arm-none-eabi-objcopy", "--strip-debug", "--remove-relocations=*",
         "--remove-section=.external_app_*",
         os.path.join(firmware_dir, "application.elf"), symbols], stderr=subprocess.DEVNULL)
    firmware = parse_nm(output_of(["arm-none-eabi-nm", symbols]))

    script, elf, binary = (os.path.join(work, n) for n in ("app.ld", "app.elf", "app.bin"))
    with open(script, "w") as f:
        f.write(LINKER_SCRIPT)
    info("Linking against the firmware addresses")
    run(["arm-none-eabi-ld", "-T", script, "--gc-sections", "--emit-relocs",
         "-e", "_application_information_" + APP, "-Map=" + os.path.join(work, "app.map"),
         "-o", elf, "--just-symbols=" + symbols] + objects)
    run(["arm-none-eabi-objcopy", "-O", "binary", "--only-section=" + SECTION, elf, binary])
    with open(binary, "rb") as f:
        raw = f.read()

    missing = output_of(["arm-none-eabi-nm", "-u", elf]).split()
    if missing:
        raise BuildError("not in the firmware: " + ", ".join(missing))
    app_symbols = {name: [p for p in places if LINK_ADDRESS <= p[0] < LINK_ADDRESS + len(raw)]
                   for name, places in parse_nm(output_of(["arm-none-eabi-nm", elf])).items()}
    calls = check_veneers(raw, app_symbols, firmware)
    image = make_image(raw, parse_relocations(output_of(["arm-none-eabi-readelf", "-rW", elf]), SECTION),
                       firmware)
    if len(image) > code_size:
        raise BuildError("the app has {} bytes, but only {} fit".format(len(image), code_size))

    ppma = os.path.join(firmware_dir, APP + ".ppma")
    with open(ppma, "wb") as f:
        f.write(image)
    info("{} firmware functions checked, {} bytes".format(calls, len(image)))
    return ppma


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--mayhem", metavar="PATH", help="Mayhem firmware source")
    parser.add_argument("--fetch", action="store_true", help="get the Mayhem source into PATH and stop")
    parser.add_argument("--release", metavar="TAG", help="with --fetch: release to get (default: latest stable)")
    parser.add_argument("--install-toolchain", action="store_true",
                        help="install ARM GCC {} into build/toolchain and stop".format(GCC_VERSION))
    parser.add_argument("--firmware-version", metavar="VERSION", default=os.environ.get("VERSION_STRING"),
                        help="version shown on the device (default: from the checked out release)")
    parser.add_argument("--generator", help="CMake generator")
    parser.add_argument("-j", "--jobs", type=int, default=os.cpu_count() or 1)
    args = parser.parse_args()
    try:
        if args.install_toolchain:
            install_toolchain()
            return 0
        if not args.mayhem:
            parser.error("--mayhem is required")
        mayhem = os.path.realpath(args.mayhem)
        if args.fetch:
            fetch_firmware(mayhem, args.release)
            return 0
        restore_firmware_source(mayhem)
        version = firmware_version(mayhem, args.firmware_version)
        use_toolchain()
        ppma = link_app(build_firmware(mayhem, version, args.generator, args.jobs))
        info("Built {} for Mayhem {} on HackRF + PortaPack".format(ppma, version))
        return 0
    except BuildError as error:
        print("[ERROR] {}".format(error), file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
