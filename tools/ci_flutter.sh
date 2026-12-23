#!/usr/bin/env bash
# Instala en la máquina de GitHub el mismo Flutter con el que se creó el proyecto (.metadata),
# desde el archivo oficial y comprobando su sha256.
set -euo pipefail
cd "$(dirname "$0")/.."

rev=$(sed -n 's/^ *revision: "\(.*\)"/\1/p' .metadata | head -1)
base=https://storage.googleapis.com/flutter_infra_release/releases
arch=$([[ $(uname -m) == arm64 ]] && echo arm64 || echo x64)
read -r archivo sha < <(curl -fsSL "$base/releases_macos.json" | python3 -c '
import json, sys
rev, arch = sys.argv[1:]
r = [x for x in json.load(sys.stdin)["releases"] if x["hash"] == rev and x["dart_sdk_arch"] == arch]
if not r: sys.exit(f"no hay Flutter {rev} para {arch}")
print(r[0]["archive"], r[0]["sha256"])' "$rev" "$arch")
echo "Flutter: $archivo"
curl -fsSL "$base/$archivo" -o "$RUNNER_TEMP/flutter.zip"
echo "$sha  $RUNNER_TEMP/flutter.zip" | shasum -a 256 -c -
unzip -q "$RUNNER_TEMP/flutter.zip" -d "$RUNNER_TEMP"
echo "$RUNNER_TEMP/flutter/bin" >> "$GITHUB_PATH"
"$RUNNER_TEMP/flutter/bin/flutter" --version
