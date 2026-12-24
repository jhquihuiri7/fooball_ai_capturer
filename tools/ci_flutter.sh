#!/usr/bin/env bash
# Instala en la máquina de GitHub el mismo Flutter con el que se creó el proyecto (.metadata),
# desde el archivo oficial y comprobando su sha256.
set -euo pipefail
cd "$(dirname "$0")/.."

rev=$(sed -n 's/^ *revision: "\(.*\)"/\1/p' .metadata | head -1)
base=https://storage.googleapis.com/flutter_infra_release/releases
arch=$([[ $(uname -m) == arm64 ]] && echo arm64 || echo x64)
so=$([[ $(uname -s) == Darwin ]] && echo macos || echo linux)
read -r archivo sha < <(curl -fsSL "$base/releases_$so.json" | python3 -c '
import json, sys
rev, arch = sys.argv[1:]
r = [x for x in json.load(sys.stdin)["releases"] if x["hash"] == rev and x["dart_sdk_arch"] == arch]
if not r: sys.exit(f"no hay Flutter {rev} para {arch}")
print(r[0]["archive"], r[0]["sha256"])' "$rev" "$arch")
echo "Flutter: $archivo"
bajado="$RUNNER_TEMP/$(basename "$archivo")"
curl -fsSL "$base/$archivo" -o "$bajado"
echo "$sha  $bajado" | shasum -a 256 -c -
# El del Mac viene en zip y el de Linux en tar.xz.
case "$bajado" in
  *.zip) unzip -q "$bajado" -d "$RUNNER_TEMP" ;;
  *) tar -xf "$bajado" -C "$RUNNER_TEMP" ;;
esac
echo "$RUNNER_TEMP/flutter/bin" >> "$GITHUB_PATH"
"$RUNNER_TEMP/flutter/bin/flutter" --version
