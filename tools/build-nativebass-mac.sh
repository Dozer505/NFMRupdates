#!/bin/bash
# Builds a universal (x86_64 + arm64) libNativeBass.jnilib for macOS from the
# upstream NativeBass 1.1.1 sources — the version matching the game jar's
# NATIVEBASS_JAR_VERSION (0x10101). The copy shipped in the game repo since
# 2012 is ppc/i386/x86_64 only, so it cannot load on Apple Silicon.
#
# Run on macOS (locally, or via the "Build NativeBass macOS library" workflow):
#   tools/build-nativebass-mac.sh [output.jnilib]
# Needs: Xcode CLT (clang++), curl, unzip, git, and a JDK (for jni.h) —
# JAVA_HOME or /usr/libexec/java_home. Downloads bass24-osx.zip (libbass +
# headers) and clones jerome-jouvie/NativeBass@1.1.1. BASS is binary-compatible
# across 2.4.x, so linking the current libbass.dylib is fine.
#
# Afterwards: replace game/lib/dlls/mac/libNativeBass.jnilib with the output
# and commit it in the game repo.
set -euo pipefail

OUT="${1:-libNativeBass.jnilib}"
NB_VERSION="1.1.1"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

if [ -z "${JAVA_HOME:-}" ]; then
  JAVA_HOME="$(/usr/libexec/java_home -v 17 2>/dev/null || /usr/libexec/java_home 2>/dev/null || true)"
fi
[ -n "${JAVA_HOME:-}" ] && [ -f "$JAVA_HOME/include/jni.h" ] || {
  echo "::error::JDK not found (set JAVA_HOME or install a JDK 17+)"; exit 1; }
echo "JAVA_HOME=$JAVA_HOME"

cd "$WORK"
curl -fsSL -o bass24-osx.zip https://www.un4seen.com/files/bass24-osx.zip
unzip -o -q bass24-osx.zip -d bass
git clone --quiet --depth 1 --branch "$NB_VERSION" \
  https://github.com/jerome-jouvie/NativeBass.git nb

# The 2010-era sources include <JavaVM/jni.h>. Modern macOS may still ship a
# JavaVM.framework directory, but it no longer contains jni.h (that lives in
# the JDK's include/) — so always shim <JavaVM/jni.h> to the JDK header and
# never link the framework. JNI symbols resolve from the host JVM at load.
# Plugin headers (bassenc.h, bass_fx.h, ...) come from nb/src-c-win: upstream
# vendors all eleven there at this tag, including for plugins whose macOS
# downloads un4seen no longer publishes (fx/aac/ac3/alac/mpc/spx). The .cpp
# files only declare against them; plugin functions bind lazily at runtime
# (and the game never calls the FX/AAC/etc. APIs).
# NOTE: plain strings, not arrays — macOS /bin/bash is 3.2, where expanding
# an empty array under `set -u` is a fatal "unbound variable" error.
mkdir -p shim/JavaVM
ln -s "$JAVA_HOME/include/jni.h" shim/JavaVM/jni.h
EXTRA_INCLUDES="-I shim"
FRAMEWORK_FLAGS=""

# shellcheck disable=SC2086 # word splitting of the flag strings above is intended
clang++ -arch x86_64 -arch arm64 -dynamiclib -O2 -std=gnu++14 \
  -I bass/c \
  -I nb/src-c-win \
  -I "$JAVA_HOME/include" -I "$JAVA_HOME/include/darwin" \
  -I nb/src-c-mac \
  nb/src-c-mac/*.cpp \
  -L bass -lbass \
  $FRAMEWORK_FLAGS \
  -Wl,-install_name,@loader_path/libNativeBass.jnilib \
  -o libNativeBass.jnilib

echo "Built slices: $(lipo -info libNativeBass.jnilib)"
lipo -info libNativeBass.jnilib | grep -q arm64 || { echo "::error::arm64 slice missing"; exit 1; }
lipo -info libNativeBass.jnilib | grep -q x86_64 || { echo "::error::x86_64 slice missing"; exit 1; }

cp libNativeBass.jnilib "$OUT"
[ -f "$OUT" ] || { echo "::error::output file missing: $OUT"; exit 1; }
echo "Wrote $OUT ($(stat -f %z "$OUT") bytes). Next: replace lib/dlls/mac/libNativeBass.jnilib in the game repo and commit."
