#!/bin/bash
#
# Shared by docker-entrypoint.sh, build_portapack_app.sh and
# build_portapack_app_wsl.sh. The caller defines print_info, print_warning and
# print_error before sourcing this file.
#
# An external app is linked against absolute addresses inside the firmware, so
# mdk_predator.ppma only works with the firmware from the same build. That is
# why these functions build and hand over both as one package.

MAYHEM_REPO="${MAYHEM_REPO:-https://github.com/portapack-mayhem/mayhem-firmware.git}"
MAYHEM_EXPECTED_GCC="9.2.1"
MAYHEM_PACKAGE="firmware/portapack-mayhem_OCI.ppfw.tar"
MAYHEM_COMMON_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# The tag (or branch) to build: MAYHEM_VERSION if set, else mayhem-version.txt
mayhem_version() {
    if [ -n "${MAYHEM_VERSION:-}" ]; then
        echo "$MAYHEM_VERSION"
    else
        tr -d '[:space:]' < "$MAYHEM_COMMON_DIR/../mayhem-version.txt"
    fi
}

# Usage: fetch_mayhem DIR [REFETCH]
# Clones the pinned version into DIR, or moves an existing clone to it.
# REFETCH=1 asks GitHub again even if the version is already there, which
# matters when MAYHEM_VERSION names a branch.
fetch_mayhem() {
    local dir="$1" refetch="${2:-0}" version target cmake_file
    version="$(mayhem_version)"

    if [ ! -e "$dir/.git" ]; then
        if [ -d "$dir" ] && [ -n "$(ls -A "$dir")" ]; then
            print_error "Directory exists but is not a git repository: $dir"
            print_error "Please remove it or use a different path"
            return 1
        fi
        print_info "Cloning Mayhem $version from GitHub (this may take several minutes)..."
        git clone --depth 1 --branch "$version" "$MAYHEM_REPO" "$dir" || return 1
        git -C "$dir" submodule update --init --recursive || return 1
        return 0
    fi

    target="$(git -C "$dir" rev-parse -q --verify "refs/tags/$version^{commit}" || true)"
    if [ -z "$target" ] || [ "$refetch" = "1" ]; then
        print_info "Fetching Mayhem $version..."
        local depth=()
        if [ "$(git -C "$dir" rev-parse --is-shallow-repository)" = "true" ]; then
            depth=(--depth 1)
        fi
        if git -C "$dir" fetch "${depth[@]}" "$MAYHEM_REPO" "+refs/tags/$version:refs/tags/$version" 2>/dev/null; then
            target="$(git -C "$dir" rev-parse "refs/tags/$version^{commit}")"
        elif git -C "$dir" fetch "${depth[@]}" "$MAYHEM_REPO" "$version"; then
            target="$(git -C "$dir" rev-parse "FETCH_HEAD^{commit}")"
        else
            print_error "Could not fetch Mayhem $version"
            return 1
        fi
    fi

    if [ "$(git -C "$dir" rev-parse HEAD)" = "$target" ]; then
        print_info "Mayhem $version already checked out"
        return 0
    fi

    print_info "Switching the existing Mayhem clone to $version..."
    # Our own registration in this tracked file would block the checkout. It is
    # added again during integration.
    cmake_file="firmware/application/external/external.cmake"
    if ! git -C "$dir" diff --quiet -- "$cmake_file"; then
        cp "$dir/$cmake_file" "$dir/$cmake_file.previous"
        print_warning "Resetting $cmake_file (your copy: external.cmake.previous)"
        git -C "$dir" checkout -q -- "$cmake_file" || return 1
    fi
    if ! git -C "$dir" checkout -q --detach "$target"; then
        print_error "Could not switch $dir to $version. Commit or remove your changes there first."
        return 1
    fi
    git -C "$dir" submodule update --init --recursive || return 1
    # Objects from another Mayhem version must not end up in this build
    rm -rf "$dir/build"
}

# Usage: mayhem_build_label DIR
# The device lists an app only if its version label equals the firmware's. The
# "-mdk" suffix keeps official apps off this firmware and this app off official
# firmware: their addresses can differ even when both are built from one tag.
mayhem_build_label() {
    local version tag_commit head
    version="$(mayhem_version)"
    head="$(git -C "$1" rev-parse HEAD 2>/dev/null || true)"
    tag_commit="$(git -C "$1" rev-parse -q --verify "refs/tags/$version^{commit}" 2>/dev/null || true)"
    if [ -n "$head" ] && [ "$head" = "$tag_commit" ]; then
        echo "$version-mdk"
    elif [ -n "$head" ]; then
        echo "${head:0:7}-mdk"
    else
        echo "custom-mdk"
    fi
}

warn_if_wrong_compiler() {
    local found
    found="$(arm-none-eabi-gcc -dumpfullversion 2>/dev/null || true)"
    if [ "$found" != "$MAYHEM_EXPECTED_GCC" ]; then
        print_warning "Mayhem expects arm-none-eabi-gcc $MAYHEM_EXPECTED_GCC, found ${found:-none}."
        print_warning "Newer versions can fail to build the full firmware. The Docker build"
        print_warning "(docker-build.sh, .ps1 or .bat) comes with the right one."
    fi
}

# Usage: build_mayhem_package DIR make|ninja [extra build arguments]
build_mayhem_package() {
    local dir="$1" tool="$2" label jobs
    shift 2
    label="$(mayhem_build_label "$dir")"
    jobs="$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)"
    if [ "$label" != "$(mayhem_version)-mdk" ]; then
        print_warning "$dir is not at Mayhem $(mayhem_version); building the version found there."
    fi
    warn_if_wrong_compiler

    mkdir -p "$dir/build"
    # A failed build must not leave an older package behind to be picked up
    rm -f "$dir/build/$MAYHEM_PACKAGE"

    local generator="Unix Makefiles" cache="$dir/build/CMakeCache.txt"
    if [ "$tool" = "ninja" ]; then
        generator="Ninja"
    fi
    # CMake refuses to reuse a build directory made for the other tool
    if [ -f "$cache" ] && ! grep -q "^CMAKE_GENERATOR:INTERNAL=$generator$" "$cache"; then
        print_info "Build tool changed, starting with a clean build directory"
        rm -rf "$dir/build"
        mkdir -p "$dir/build"
    fi

    print_info "Building Mayhem firmware and apps as $label..."
    if ! (cd "$dir/build" && export VERSION_STRING="$label" &&
          cmake -G "$generator" .. && "$tool" -j"$jobs" ppfw "$@"); then
        print_error "Build failed"
        warn_if_wrong_compiler
        return 1
    fi
}

# Usage: copy_install_files DIR OUTPUT_DIR
copy_install_files() {
    local dir="$1" out="$2" label package app contents
    label="$(mayhem_build_label "$dir")"
    package="$dir/build/$MAYHEM_PACKAGE"
    app="$dir/build/firmware/application/mdk_predator.ppma"

    if [ ! -f "$package" ] || [ ! -f "$app" ]; then
        print_error "Build output not found: $package and $app"
        return 1
    fi
    contents="$(tar -tf "$package")" || return 1
    if ! grep -q '^FIRMWARE/.*\.bin$' <<< "$contents"; then
        print_error "The package holds no firmware: $package"
        return 1
    fi
    if ! tar -xOf "$package" APPS/mdk_predator.ppma 2>/dev/null | cmp -s - "$app"; then
        print_error "The package does not hold this build of mdk_predator.ppma: $package"
        return 1
    fi

    mkdir -p "$out"
    rm -f "$out"/mayhem_*-mdk.ppfw.tar
    cp "$package" "$out/mayhem_$label.ppfw.tar"
    cp "$app" "$out/"
    cp "$MAYHEM_COMMON_DIR/../mdk_predator.conf" "$out/"

    {
        echo "MDK-Predator for PortaPack Mayhem ($label)"
        echo "Built on: $(date)"
        echo ""
        echo "For HackRF One with PortaPack (H1, H2, H4M). Not for HackRF Pro or PortaRF."
        echo ""
        echo "Files:"
        echo "  - mayhem_$label.ppfw.tar   Firmware with all matching apps, MDK-Predator included"
        echo "  - mdk_predator.conf   Configuration file"
        echo "  - mdk_predator.ppma   The app alone (already inside the package)"
        echo ""
        print_install_steps "$label"
    } > "$out/README.txt"

    print_info "Output copied to: $out"
    ls -lh "$out"
}

# Usage: print_install_steps LABEL
print_install_steps() {
    cat << STEPS
Installation:
  1. Copy mayhem_$1.ppfw.tar to /FIRMWARE/ on the SD card (FAT32)
  2. Copy mdk_predator.conf to /MDK-PREDATOR/config/ on the SD card
  3. On the PortaPack, open Utilities > Flash Utility and select the .ppfw.tar file.
     This replaces the firmware and the apps in /APPS/ with the ones from this build.
  4. After the restart, open Utilities > MDK-Predator

Do not copy only mdk_predator.ppma. The app works only with the firmware from
the same build, and stays hidden in the menu on any other firmware.
STEPS
}
