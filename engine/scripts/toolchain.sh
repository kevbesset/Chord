#!/usr/bin/env bash
# Builds the clang/LLVM toolchain Chord's Chromium is compiled with, from LLVM's
# release sources, into engine/vendor/llvm/<version> (engine/vendor/llvm/current links
# to it). build.sh gives it to Chromium as clang_base_path, and runs this script
# first: a new VERSION here is built on the next build.
#
#   engine/scripts/toolchain.sh          # about an hour on an M1 Max, once per version
#
# Why not ungoogled-chromium-macos's prebuilt LLVM: it pins LLVM 23.1.0, whose linker
# can't read the macOS 27 SDK (Xcode 27's .tbd files list an `arm64e.x1` target that
# LLVM learned in 23.1.3). With this toolchain Chromium builds against Xcode's SDK.
set -euo pipefail

VERSION="23.1.6"
SHA256="d3b86ab29cfb4445a6652e5c2642ccc75e04e38084dde3701d323320f35a31da"

ENGINE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
LLVM_DIR="$ENGINE_DIR/vendor/llvm"
PREFIX="$LLVM_DIR/$VERSION"
WORK="$LLVM_DIR/work-$VERSION"
TARBALL="$LLVM_DIR/llvm-project-$VERSION.src.tar.xz"

if [ -x "$PREFIX/bin/clang" ] && [ -f "$PREFIX/.chord-complete" ]; then
  ln -sfn "$VERSION" "$LLVM_DIR/current"
  echo "LLVM $VERSION already built: $PREFIX"
  exit 0
fi
command -v cmake >/dev/null || { echo "CMake is missing: brew install cmake"; exit 1; }
command -v ninja >/dev/null || { echo "Ninja is missing: brew install ninja"; exit 1; }

mkdir -p "$LLVM_DIR"
if [ ! -f "$TARBALL" ] || ! echo "$SHA256  $TARBALL" | shasum -a 256 -c --status; then
  curl -fL --retry 3 -o "$TARBALL" \
    "https://github.com/llvm/llvm-project/releases/download/llvmorg-$VERSION/llvm-project-$VERSION.src.tar.xz"
  echo "$SHA256  $TARBALL" | shasum -a 256 -c
fi

SOURCE="$WORK/llvm-project-$VERSION.src"
if [ ! -d "$SOURCE" ]; then
  mkdir -p "$WORK"
  tar -xf "$TARBALL" -C "$WORK"
fi

# clang, lld and compiler-rt (builtins and profile: what Chromium links), for arm64
# and x86_64 targets. No assertions, tests, sanitizers or lldb.
cmake -G Ninja -S "$SOURCE/llvm" -B "$WORK/build" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DLLVM_ENABLE_PROJECTS="clang;lld" \
  -DLLVM_ENABLE_RUNTIMES="compiler-rt" \
  -DLLVM_TARGETS_TO_BUILD="AArch64;X86" \
  -DLLVM_ENABLE_ASSERTIONS=OFF \
  -DLLVM_APPEND_VC_REV=OFF \
  -DLLVM_ENABLE_ZSTD=OFF \
  -DLLVM_ENABLE_LIBXML2=OFF \
  -DLLVM_INCLUDE_TESTS=OFF \
  -DLLVM_INCLUDE_EXAMPLES=OFF \
  -DLLVM_INCLUDE_BENCHMARKS=OFF \
  -DLLVM_INCLUDE_DOCS=OFF \
  -DCLANG_INCLUDE_TESTS=OFF \
  -DCOMPILER_RT_BUILD_SANITIZERS=OFF \
  -DCOMPILER_RT_BUILD_XRAY=OFF \
  -DCOMPILER_RT_BUILD_LIBFUZZER=OFF \
  -DCOMPILER_RT_BUILD_MEMPROF=OFF \
  -DCOMPILER_RT_BUILD_ORC=OFF \
  -DCOMPILER_RT_BUILD_CTX_PROFILE=OFF \
  -DCOMPILER_RT_ENABLE_IOS=OFF \
  -DCOMPILER_RT_ENABLE_WATCHOS=OFF \
  -DCOMPILER_RT_ENABLE_TVOS=OFF \
  -DCOMPILER_RT_ENABLE_XROS=OFF \
  -DDARWIN_osx_ARCHS="arm64;x86_64" \
  -DDARWIN_osx_BUILTIN_ARCHS="arm64;x86_64"
ninja -C "$WORK/build" install

# With the macOS 27 SDK, clang 23 calls class methods through `objc_msgSendClass$…`
# stubs that its own linker can't resolve yet. clang reads clang.cfg next to itself on
# every run: Chromium needs no patch for it.
for driver in clang clang++; do
  echo "-fno-objc-msgsend-class-selector-stubs" > "$PREFIX/bin/$driver.cfg"
done

touch "$PREFIX/.chord-complete"
ln -sfn "$VERSION" "$LLVM_DIR/current"
rm -rf "$WORK"
echo "LLVM $VERSION built: $PREFIX"
