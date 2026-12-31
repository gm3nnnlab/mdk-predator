#!/bin/bash
#
# Tests scripts/mayhem_common.sh with small local git repositories and stand-in
# build tools. Needs no network, ARM compiler or Docker.

cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 1
ROOT="$PWD"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

print_info() { echo "INFO $1"; }
print_warning() { echo "WARN $1"; }
print_error() { echo "ERROR $1"; }

export GIT_CONFIG_GLOBAL="$WORK/gitconfig" GIT_CONFIG_NOSYSTEM=1
git config --global user.name test
git config --global user.email test@example.com
git config --global init.defaultBranch next
git config --global advice.detachedHead false
# Lets the shallow clone and fetch options apply to local paths too
MAYHEM_REPO="file://$WORK/upstream"
unset MAYHEM_VERSION VERSION_STRING

. scripts/mayhem_common.sh

PASSED=0
FAILED=0
check() {
    if eval "$2"; then
        echo "  ✓ $1"
        PASSED=$((PASSED + 1))
    else
        echo "  ✗ $1"
        FAILED=$((FAILED + 1))
    fi
}

PIN="$(cat mayhem-version.txt)"
CMAKE_FILE="firmware/application/external/external.cmake"

# Upstream: old commit, then the pinned tag, then newer untagged code
mkdir -p "$WORK/upstream/$(dirname $CMAKE_FILE)"
cd "$WORK/upstream" || exit 1
git init -q
commit() { echo "$1" > code; echo "list $1" > "$CMAKE_FILE"; git add -A; git commit -qm "$1"; }
commit old
commit pinned; git tag "$PIN"
commit newer
cd "$ROOT" || exit 1

echo "Pinned version"
check "mayhem_version reads mayhem-version.txt" '[ "$(mayhem_version)" = "$PIN" ]'
check "MAYHEM_VERSION overrides it" '[ "$(MAYHEM_VERSION=next mayhem_version)" = next ]'

echo "Getting Mayhem"
mkdir "$WORK/empty"    # Docker creates the volume as an empty directory
fetch_mayhem "$WORK/empty" > /dev/null 2>&1
check "clones the pinned tag into an empty directory" '[ "$(cat "$WORK/empty/code")" = pinned ]'

git clone -q --depth 1 "$MAYHEM_REPO" "$WORK/volume"
echo "mdk_predator" >> "$WORK/volume/$CMAKE_FILE"
mkdir "$WORK/volume/build"
fetch_mayhem "$WORK/volume" > /dev/null 2>&1
check "moves an existing newer clone to the pinned tag" '[ "$(cat "$WORK/volume/code")" = pinned ]'
check "removes objects built from the other version" '[ ! -d "$WORK/volume/build" ]'
check "keeps a copy of the edited external.cmake" 'grep -q mdk_predator "$WORK/volume/$CMAKE_FILE.previous"'

mkdir "$WORK/volume/build"
echo "mdk_predator" >> "$WORK/volume/$CMAKE_FILE"
fetch_mayhem "$WORK/volume" > /dev/null 2>&1
check "leaves a clone at the pinned tag alone" \
    '[ -d "$WORK/volume/build" ] && grep -q mdk_predator "$WORK/volume/$CMAKE_FILE"'

git clone -q "$MAYHEM_REPO" "$WORK/edited"
echo "my change" >> "$WORK/edited/code"
check "refuses to overwrite other local changes" '! fetch_mayhem "$WORK/edited" > /dev/null 2>&1'
check "local changes are still there" 'grep -q "my change" "$WORK/edited/code"'

mkdir "$WORK/files"; touch "$WORK/files/mine"
check "refuses a directory with other files" '! fetch_mayhem "$WORK/files" > /dev/null 2>&1'

git clone -q "$MAYHEM_REPO" "$WORK/branch"
git -C "$WORK/branch" checkout -q "$PIN"
MAYHEM_VERSION=next fetch_mayhem "$WORK/branch" > /dev/null 2>&1
check "MAYHEM_VERSION can name a branch" '[ "$(cat "$WORK/branch/code")" = newer ]'

echo "Version label"
check "pinned tag gets the tag with -mdk" '[ "$(mayhem_build_label "$WORK/volume")" = "$PIN-mdk" ]'
check "other commits get their hash with -mdk" \
    '[ "$(mayhem_build_label "$WORK/branch")" = "$(git -C "$WORK/branch" rev-parse HEAD | head -c 7)-mdk" ]'

# Stand-in tools: "make" writes the files the real ppfw target writes
mkdir "$WORK/bin"
cat > "$WORK/bin/cmake" << 'TOOL'
#!/bin/bash
echo "CMAKE_GENERATOR:INTERNAL=$2" > CMakeCache.txt
TOOL
cat > "$WORK/bin/make" << 'TOOL'
#!/bin/bash
[ -z "$FAIL_BUILD" ] || exit 2
echo "$VERSION_STRING $*" > make_call
mkdir -p firmware/application tar/FIRMWARE tar/APPS
echo app > firmware/application/mdk_predator.ppma
echo firmware > "tar/FIRMWARE/portapack-mayhem_$VERSION_STRING.bin"
cp firmware/application/mdk_predator.ppma tar/APPS/
(cd tar && tar -cf ../firmware/portapack-mayhem_OCI.ppfw.tar *)
TOOL
cp "$WORK/bin/make" "$WORK/bin/ninja"
printf '#!/bin/bash\necho 9.2.1\n' > "$WORK/bin/arm-none-eabi-gcc"
chmod +x "$WORK/bin/"*
PATH="$WORK/bin:$PATH"

echo "Building"
DIR="$WORK/volume"
PKG="$DIR/build/$MAYHEM_PACKAGE"
build_mayhem_package "$DIR" make > "$WORK/log" 2>&1
check "builds the ppfw target with the label as version" \
    'grep -Eq "^$PIN-mdk .*ppfw" "$DIR/build/make_call"'
check "no compiler warning for 9.2.1" '! grep -q WARN "$WORK/log"'
check "make to ninja in the same clone works" \
    'build_mayhem_package "$DIR" ninja > /dev/null 2>&1 && grep -q "=Ninja" "$DIR/build/CMakeCache.txt"'
printf '#!/bin/bash\necho 13.2.1\n' > "$WORK/bin/arm-none-eabi-gcc"
build_mayhem_package "$DIR" make > "$WORK/log" 2>&1
check "warns about another compiler" 'grep -q "found 13.2.1" "$WORK/log"'

echo "Output"
OUT="$WORK/out"
mkdir "$OUT"
touch "$OUT/mayhem_v2.0.0-mdk.ppfw.tar" "$OUT/mayhem_v2.0.0_OCI.ppfw.tar"
copy_install_files "$DIR" "$OUT" > /dev/null
check "copies package, app, config and README" \
    '[ -s "$OUT/mayhem_$PIN-mdk.ppfw.tar" ] && [ -s "$OUT/mdk_predator.ppma" ] && [ -s "$OUT/mdk_predator.conf" ] && [ -s "$OUT/README.txt" ]'
check "README names the package" 'grep -q "Copy mayhem_$PIN-mdk.ppfw.tar to /FIRMWARE/" "$OUT/README.txt"'
check "removes our older package but no other file" \
    '[ ! -e "$OUT/mayhem_v2.0.0-mdk.ppfw.tar" ] && [ -e "$OUT/mayhem_v2.0.0_OCI.ppfw.tar" ]'

echo different > "$DIR/build/firmware/application/mdk_predator.ppma"
check "refuses a package with another build of the app" '! copy_install_files "$DIR" "$OUT" > /dev/null'
(cd "$DIR/build/tar" && tar -cf "$PKG" APPS)
check "refuses a package without firmware" '! copy_install_files "$DIR" "$OUT" > /dev/null'
check "a failed build reports failure" '! FAIL_BUILD=1 build_mayhem_package "$DIR" make > /dev/null 2>&1'
check "a failed build leaves no old package" '[ ! -e "$PKG" ] && ! copy_install_files "$DIR" "$OUT" > /dev/null'

echo ""
echo "Passed: $PASSED, Failed: $FAILED"
[ "$FAILED" -eq 0 ]
