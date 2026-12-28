#!/bin/bash
# Builds the aria2c that ships inside Downloader: for Apple silicon, with its own
# OpenSSL and without BitTorrent.
#
#   Tools/build-aria2.sh           build it, unless this version is already built
#   Tools/build-aria2.sh --force   build it again
#
# Needs only Xcode. The result goes to build/aria2: the program, and the licences
# that have to ship with it.
set -euo pipefail

aria2_version=1.37.0
aria2_sha256=60a420ad7085eb616cb6e2bdf0a7206d68ff3d37fb5a956dc44242eb2f79b66b
openssl_version=3.5.10
openssl_sha256=809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03
export MACOSX_DEPLOYMENT_TARGET=26.0

script=$(cd "$(dirname "$0")" && pwd)/$(basename "$0")
out=$(cd "$(dirname "$0")/.." && pwd)/build/aria2
stamp=$(shasum -a 256 "$script" | cut -d' ' -f1)

fail() { echo "build-aria2: $*" >&2; exit 1; }

if [ "${1:-}" != --force ] && [ -x "$out/aria2c" ] && [ "$(cat "$out/.stamp" 2>/dev/null)" = "$stamp" ]; then
  echo "aria2 $aria2_version is already built: $out/aria2c"
  exit 0
fi

# Always Xcode's compiler, even if another toolchain comes first in PATH.
clang=$(xcrun --sdk macosx --find clang) || fail "Xcode is needed to build aria2"
SDKROOT=$(xcrun --sdk macosx --show-sdk-path)
export SDKROOT
jobs=$(sysctl -n hw.ncpu)

mkdir -p "$out/downloads"
# Built outside the repository: OpenSSL can't handle spaces in its path, and this
# keeps the name of your home folder out of the program.
work=$(mktemp -d -t build-aria2)

fetch() { # url, sha256
  local file=$out/downloads/${1##*/}
  if [ ! -f "$file" ]; then
    echo "Downloading ${1##*/}"
    curl --fail --location --proto '=https' --retry 3 --silent --show-error --output "$file.part" "$1"
    mv "$file.part" "$file"
  fi
  if ! echo "$2  $file" | shasum -a 256 --check --status; then
    rm -f "$file"
    fail "${1##*/} does not match its checksum"
  fi
}

build() (
  cd "$work"
  tar -xf "$out/downloads/openssl-$openssl_version.tar.gz"
  tar -xf "$out/downloads/aria2-$aria2_version.tar.xz"

  # /etc/ssl holds the root certificates that macOS keeps up to date.
  cd "$work/openssl-$openssl_version"
  CC=$clang ./Configure darwin64-arm64-cc no-shared no-module no-apps no-docs no-tests \
    --prefix="$work/openssl" --openssldir=/etc/ssl
  nice make -j"$jobs" build_libs
  make install_dev

  # Naming the library flags here means pkg-config isn't needed and nothing from
  # Homebrew can slip in. Without c-ares, aria2 uses macOS's own name lookup, which
  # respects VPN and DNS settings. Its random numbers come from the Security framework.
  cd "$work/aria2-$aria2_version"
  ./configure --host=aarch64-apple-darwin \
    CC="$clang -arch arm64" CXX="${clang}++ -arch arm64" \
    OPENSSL_CFLAGS="-I$work/openssl/include" \
    OPENSSL_LIBS="$work/openssl/lib/libssl.a $work/openssl/lib/libcrypto.a" \
    ZLIB_CFLAGS="-I$SDKROOT/usr/include" ZLIB_LIBS=-lz \
    LIBS="-framework Security" \
    --with-openssl --without-appletls --without-gnutls --without-libnettle \
    --without-libgmp --without-libgcrypt --without-libssh2 --without-libcares \
    --without-sqlite3 --without-libxml2 --without-libexpat \
    --disable-bittorrent --disable-metalink --disable-nls --enable-websocket
  nice make -j"$jobs"
  strip -o "$work/aria2c" src/aria2c
)

fetch "https://github.com/aria2/aria2/releases/download/release-$aria2_version/aria2-$aria2_version.tar.xz" "$aria2_sha256"
fetch "https://github.com/openssl/openssl/releases/download/openssl-$openssl_version/openssl-$openssl_version.tar.gz" "$openssl_sha256"

echo "Building aria2 $aria2_version with OpenSSL $openssl_version"
# In the background, because inside an "if" bash would carry on after a failed step.
build >"$work/build.log" 2>&1 &
if ! wait $!; then
  tail -n 40 "$work/build.log" >&2
  fail "the build failed; the full log is $work/build.log"
fi
codesign --force --sign - --identifier aria2c "$work/aria2c" 2>/dev/null

# Refuse a build that would only work on this Mac, or that isn't what was asked for.
libraries=$(otool -L "$work/aria2c" | grep -v ':$' | awk '{print $1}' | sort -u)
if echo "$libraries" | grep -qv '^/usr/lib/\|^/System/Library/'; then
  fail "aria2c depends on something outside macOS: $libraries"
fi
version=$("$work/aria2c" --version)
[[ $version == "aria2 version $aria2_version"* ]] || fail "unexpected version: ${version%%$'\n'*}"
# aria2 writes OpenSSL 3.5.10 the old way, as 3.5.0j, so only the start can be compared.
[[ $version == *"OpenSSL/${openssl_version%.*}."* ]] || fail "aria2c was built without OpenSSL $openssl_version"
[[ $version != *BitTorrent* ]] || fail "BitTorrent is still enabled"

mkdir -p "$out/licenses"
cp "$work/aria2-$aria2_version/COPYING" "$out/licenses/aria2-COPYING.txt"
cp "$work/aria2-$aria2_version/LICENSE.OpenSSL" "$out/licenses/aria2-LICENSE.OpenSSL.txt"
cp "$work/aria2-$aria2_version/deps/wslay/COPYING" "$out/licenses/wslay-COPYING.txt"
cp "$work/openssl-$openssl_version/LICENSE.txt" "$out/licenses/openssl-LICENSE.txt"
mv "$work/aria2c" "$out/aria2c"
echo "$stamp" >"$out/.stamp"
rm -rf "$work"
echo "Built $out/aria2c ($(lipo -archs "$out/aria2c"), $(du -h "$out/aria2c" | cut -f1 | tr -d ' '))"
