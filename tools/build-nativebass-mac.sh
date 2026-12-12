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

# The 2010-era sources include <JavaVM/jni.h>. Modern macOS still ships a
# JavaVM.framework directory, but without jni.h in it — and clang treats
# <JavaVM/...> as a framework include, so an -I shim is never consulted.
# Rewrite the one occurrence to the JDK's jni.h (found via the
# -I "$JAVA_HOME/include" below) in the cloned sources instead.
# LC_ALL=C: the file is Latin-1 (Jouvie's copyright header) — BSD sed's RE
# engine rejects it as an "illegal byte sequence" under a UTF-8 locale.
LC_ALL=C sed -i '' 's|#include <JavaVM/jni.h>|#include "jni.h"|' nb/src-c-mac/Includes.h
LC_ALL=C grep -q '#include "jni.h"' nb/src-c-mac/Includes.h || { echo "::error::jni.h include patch failed"; exit 1; }
# Plugin headers (bassenc.h, bass_fx.h, ...) come from nb/src-c-win: upstream
# vendors all eleven there at this tag, including for plugins whose macOS
# downloads un4seen no longer publishes (fx/aac/ac3/alac/mpc/spx). The .cpp
# files only declare against them; plugin functions bind lazily at runtime
# (and the game never calls the FX/AAC/etc. APIs).
# nb/src-c-win ALSO comes first for bass.h itself: the vendored header is
# era-matched to these sources (EAX presets, BASS_INFO/BASS_SAMPLE fields
# that current bass.h dropped), while the link still uses the current
# universal libbass.dylib — its core streaming ABI is stable across 2.4.x,
# and the stale INFO/SAMPLE converters are never called by the game.
# -undefined dynamic_lookup: the wrapper references add-on symbols
# (BASS_AAC_*, BASS_Encode_*, ...) that live in the plugin dylibs, which
# BassInit loads AFTER this library — they must bind lazily at call time,
# as they did in the original 2012 build. (Several plugins have no macOS
# build at all anymore; those symbols are simply never called.)
# libbass is linked via a copy whose install id is rewritten to
# @loader_path/libbass.dylib (the original 2012 library references it
# exactly that way, resolving next to the .jnilib with no LC_RPATH needed).
# Plain -lbass would record libbass's own @rpath id, which dyld cannot
# resolve from a library carrying no rpath of its own.
mkdir -p link
cp bass/libbass.dylib link/libbass.dylib
install_name_tool -id @loader_path/libbass.dylib link/libbass.dylib
# Per-arch deployment targets, then lipo: a single clang invocation stamps
# BOTH slices with the build machine's macOS version as the minimum (26.0
# on current runners), and dyld then refuses the library on every older
# macOS. Match upstream libbass instead: x86_64 from 10.6, arm64 from 11.0.
build_arch() {
  clang++ -arch "$1" -mmacosx-version-min="$2" -dynamiclib -O2 -std=gnu++14 \
    -I nb/src-c-win \
    -I bass/c \
    -I "$JAVA_HOME/include" -I "$JAVA_HOME/include/darwin" \
    -I nb/src-c-mac \
    nb/src-c-mac/*.cpp \
    -L link -lbass \
    -Wl,-undefined,dynamic_lookup \
    -Wl,-install_name,@loader_path/libNativeBass.jnilib \
    -o "$3"
}
build_arch x86_64 10.6 libNativeBass-x86_64.jnilib
build_arch arm64 11.0 libNativeBass-arm64.jnilib
lipo -create libNativeBass-x86_64.jnilib libNativeBass-arm64.jnilib -output libNativeBass.jnilib

echo "Built slices: $(lipo -info libNativeBass.jnilib)"
lipo -info libNativeBass.jnilib | grep -q arm64 || { echo "::error::arm64 slice missing"; exit 1; }
lipo -info libNativeBass.jnilib | grep -q x86_64 || { echo "::error::x86_64 slice missing"; exit 1; }
echo "Linked libraries (must show @loader_path/libbass.dylib):"
otool -L libNativeBass.jnilib | grep libbass

cp libNativeBass.jnilib "$OUT"
[ -f "$OUT" ] || { echo "::error::output file missing: $OUT"; exit 1; }
echo "Wrote $OUT ($(stat -f %z "$OUT") bytes). Next: replace lib/dlls/mac/libNativeBass.jnilib in the game repo and commit."
