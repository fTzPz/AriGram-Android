#!/usr/bin/env bash
# Build the modified translation unit with upstream source flags, without Telegram credentials.
set -euo pipefail
cd "$(dirname "$0")/.."
tree=$(realpath "${1:-upstream}")
ndk=${ARIGRAM_NDK_HOME:-$ANDROID_HOME/ndk/27.2.12479018}
grep -Eq '^Pkg.Revision *= *27\.2\.12479018[[:space:]]*$' "$ndk/source.properties"
tools="$ANDROID_HOME/cmake/3.22.1/bin"
export PATH="$tools:$PATH"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
for abi in arm64-v8a armeabi-v7a x86_64 x86; do
  out="$work/$abi"
  cmake -S ci/widget -B "$out" -G Ninja -DCLIENT_TREE="$tree" \
    -DCMAKE_TOOLCHAIN_FILE="$ndk/build/cmake/android.toolchain.cmake" \
    -DANDROID_ABI="$abi" -DANDROID_PLATFORM=android-24 \
    -DANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES=ON -DCMAKE_BUILD_TYPE=Release
  if [[ "${2:-}" == --full ]]; then
    cmake --build "$out" --target twidget --parallel 2
    bash ci/check-widget-elf.sh "$abi" "$out/libtwidget.so"
  else
    mapfile -t objects < <(ninja -C "$out" -t targets all | sed -nE 's#^([^:]+/(renderer|twidget-onload|twidget-seccomp)\.cpp\.o):.*#\1#p')
    [[ ${#objects[@]} == 3 ]] || { echo "Unexpected widget object list" >&2; exit 1; }
    ninja -C "$out" -j1 "${objects[@]}"
  fi
  echo "Widget check passed for $abi"
done
