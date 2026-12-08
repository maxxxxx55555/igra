#!/usr/bin/env bash
set -euo pipefail

version=4.7
editor="Godot_v${version}-stable_linux.x86_64"
templates="Godot_v${version}-stable_export_templates.tpz"
base="https://github.com/godotengine/godot-builds/releases/download/${version}-stable"

case "${1:-}" in
  ''|--templates) ;;
  *) printf 'Usage: %s [--templates]\n' "$0" >&2; exit 2 ;;
esac

stage=$(mktemp -d "${RUNNER_TEMP:?}/tls-godot-download.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
cd "$stage"

curl -fLsS --retry 3 -O "$base/$editor.zip"
printf '%s  %s\n' 0b1a6c54c2c619c12e169fe9241edda4b81080b519451cec2984bf0d2c6cb73c "$editor.zip" | sha256sum --check
unzip -q "$editor.zip"
install -Dm755 "$editor" "$RUNNER_TEMP/tls-godot-bin/godot"
printf '%s\n' "$RUNNER_TEMP/tls-godot-bin" >> "${GITHUB_PATH:?}"

if [[ ${1:-} == --templates ]]; then
  curl -fLsS --retry 3 -O "$base/$templates"
  printf '%s  %s\n' 9714459dc071907c0f3d5f17d608faf69e7cda21331fc5d39c4503ffa4e99eec "$templates" | sha256sum --check
  dest="${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/${version}.stable"
  mkdir -p "$dest"
  unzip -oqj "$templates" -d "$dest" 'templates/version.txt' 'templates/windows_*x86_64*' 'templates/web_*.zip' 'templates/android_*'
fi
