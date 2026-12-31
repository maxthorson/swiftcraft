#!/bin/bash
# Reproducibly build Swiftcraft's interpreter-only (Zero) JDK 27 runtime for iOS devices.
#   tools/build-jdk-ios.sh [ios-device|ios-simulator]
#     device    -> third_party/src/jdk-swiftcraft-27/x    (static/, include/, lib/)
#     simulator -> third_party/src/jdk-swiftcraft-27/sim
# Sources are pinned; the fork's build.sh is used unmodified except EXTRA_TARGETS is made overridable.
set -euo pipefail
TARGET=${1:-ios-device}
case $TARGET in ios-device) OUTDIR=x ;; ios-simulator) OUTDIR=sim ;; *) echo "target: ios-device or ios-simulator" >&2; exit 1 ;; esac
ROOT=$(cd "$(dirname "$0")/.." && pwd)
W=$ROOT/third_party/src/build
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}
export PATH=/opt/homebrew/bin:$PATH
export BOOT_JDK=${BOOT_JDK:-$(/usr/libexec/java_home -v 26)}

JDK_REPO=https://github.com/openjdk/jdk27u.git;   JDK_TAG=jdk-27-ga; JDK_COMMIT=815ff4dc327fe17f2433c7d115a5a503af10f3c4
FORK_REPO=https://github.com/NucleusFramework/openjdk-mobile.git; FORK_COMMIT=3419b7a39841edbccdf58ba0a301340d76e73f6d

# Modules: jdeps over the 26.3 client + libraries (notes/01-feasibility-log.md), plus jdk.naming.dns (loaded by name).
MODULES="java.base java.logging java.management jdk.unsupported java.desktop java.datatransfer java.naming jdk.naming.dns
java.net.http java.xml jdk.jfr java.sql java.scripting java.rmi jdk.httpserver jdk.zipfs jdk.charsets jdk.localedata
java.prefs java.transaction.xa java.security.sasl"
# Extra natives the fork's script doesn't stage but these modules need.
EXTRA_STATIC="management prefs rmi"

mkdir -p "$W"; cd "$W"
[ -d jdk ] || git clone -q --depth 1 --branch $JDK_TAG $JDK_REPO jdk
[ "$(git -C jdk rev-parse HEAD)" = $JDK_COMMIT ] || { echo "jdk checkout is not $JDK_COMMIT" >&2; exit 1; }
[ -d openjdk-mobile ] || git clone -q $FORK_REPO openjdk-mobile
git -C openjdk-mobile checkout -q $FORK_COMMIT

cp openjdk-mobile/*.patch .

# Fork patches first (the fork's script would do this too), then ours on top. Both idempotent.
apply_once() {  # <checkout> <patch>
  if git -C "$1" apply --check "$2" 2>/dev/null; then git -C "$1" apply "$2"
  elif ! git -C "$1" apply --reverse --check "$2" 2>/dev/null; then echo "$2 doesn't apply" >&2; exit 1; fi
}
for p in openjdk-mobile.patch inprocess.patch "$ROOT"/patches/jdk/*.patch; do apply_once jdk "$(cd "$(dirname "$p")" && pwd)/$(basename "$p")"; done
# Two local changes to the fork's script: EXTRA_TARGETS overridable, and libffi 3.8.1 instead of 3.5.2
# (LWJGL 3.4.3 needs the ffi_call_plan API; the JDK and LWJGL must share one libffi in the executable).
LIBFFI_VERSION=3.8.1
sed -e 's|^EXTRA_TARGETS="\(.*\)"$|EXTRA_TARGETS=${EXTRA_TARGETS:-"\1"}|' \
    -e "s|^LIBFFI_VERSION=.*|LIBFFI_VERSION=$LIBFFI_VERSION|" openjdk-mobile/build.sh > build-swiftcraft.sh
chmod +x build-swiftcraft.sh
grep -q 'EXTRA_TARGETS=\${EXTRA_TARGETS' build-swiftcraft.sh || { echo "EXTRA_TARGETS override not applied" >&2; exit 1; }
grep -q "^LIBFFI_VERSION=$LIBFFI_VERSION" build-swiftcraft.sh || { echo "libffi version override not applied" >&2; exit 1; }
# The fork's script reuses a built libffi if present; rebuild when the version changes.
FFI_STAMP=jdk/build/mobile-runtime/libffi-$TARGET/.version
if [ "$(cat $FFI_STAMP 2>/dev/null)" != $LIBFFI_VERSION ]; then rm -rf jdk/build/mobile-runtime/libffi-$TARGET; fi

# Per-module targets only: aggregate `java` would compile tool modules that need a host JDK 27 ("buildjdk").
# Verified against `make print-targets` for the pinned commits.
targets="jdk.unsupported-java java.base-copy java.base-gendata
java.base-java java.base-copy java.base-gendata java.logging-java java.logging-copy
java.management-java jdk.unsupported-java java.desktop-java java.desktop-copy java.desktop-gendata
java.datatransfer-java java.naming-java java.net.http-java java.xml-java java.xml-copy
jdk.jfr-java jdk.jfr-copy jdk.jfr-gendata java.sql-java java.scripting-java
java.rmi-java jdk.httpserver-java jdk.zipfs-java jdk.charsets-java jdk.localedata-java
java.prefs-java java.transaction.xa-java java.security.sasl-java jdk.naming.dns-java"

MODULES=$(echo $MODULES) EXTRA_TARGETS="$targets" ./build-swiftcraft.sh $TARGET jdk dist jdk-swiftcraft-27-$TARGET
echo $LIBFFI_VERSION > $FFI_STAMP
grep -q "^#define LIBFFI_H\|libffi $LIBFFI_VERSION\|$LIBFFI_VERSION" jdk/build/mobile-runtime/libffi-$TARGET/include/ffi.h \
  || { echo "staged libffi headers are not $LIBFFI_VERSION" >&2; exit 1; }

OUT=$ROOT/third_party/src/jdk-swiftcraft-27/$OUTDIR
# Stage into a fresh directory and swap it in (Spotlight/Xcode indexing can hold the old tree open).
NEW=$OUT.new.$$; OLD=$OUT.old.$$
mkdir -p "$NEW"
tar -xzf dist/jdk-swiftcraft-27-$TARGET.tar.gz -C "$NEW"
for l in $EXTRA_STATIC; do cp "jdk/build/$TARGET-aarch64-zero-release/images/static-libs/lib/lib$l.a" "$NEW/static/"; done
[ -e "$OUT" ] && mv "$OUT" "$OLD"
mv "$NEW" "$OUT"
rm -rf "$OLD" 2>/dev/null || true
rm -rf "$OUT".new.* "$OUT".old.* 2>/dev/null || true
cat dist/jdk-swiftcraft-27-$TARGET.tar.gz.sha256
echo "modules: $(ls "$OUT/lib/modules" | wc -l | tr -d ' ')  ->  $OUT"
