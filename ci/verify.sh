#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tree=${1:-upstream}
test -d "$tree"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
python3 -m unittest discover -s tests -p test_verify_apk.py
for item in "com/wireguard/android/tunnel/1.0.20260102/tunnel-1.0.20260102.aar" "com/google/zxing/core/3.5.4/core-3.5.4.jar"; do
  file=${item##*/}
  if [ -n "${ARIGRAM_LIBRARY_DIR:-}" ]; then
    cp "$ARIGRAM_LIBRARY_DIR/$file" "$work/$file"
  else
    curl -fsSL --proto '=https' --proto-redir '=https' "https://repo.maven.apache.org/maven2/$item" -o "$work/$file"
  fi
done
(cd "$work"; sha256sum --check - <<'SUMS'
2b9c16db026496123e4db695d26d03d1958a201096c7c4c89b21077dc70f3119  tunnel-1.0.20260102.aar
71de5d89341b5fcf5dd89da7f44e84d825d0e084cdf3ec77c9abe26b0f0ceb13  core-3.5.4.jar
SUMS
)
bash tests/run.sh "$tree" "$work/tunnel-1.0.20260102.aar" "$work/core-3.5.4.jar"
