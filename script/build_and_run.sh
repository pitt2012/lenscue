#!/usr/bin/env bash
set -euo pipefail

mode="${1:-run}"
project="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
app="$project/dist/近镜提词.app"
process="CueWindow"

case "$mode" in
  run|--build|--debug|--logs|--telemetry|--verify) ;;
  *) printf 'Usage: %s [--build|--debug|--logs|--telemetry|--verify]\n' "$0" >&2; exit 2 ;;
esac

cd "$project"
module_cache="$project/.build/module-cache"
mkdir -p "$module_cache"
export CLANG_MODULE_CACHE_PATH="$module_cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$module_cache"
swift build --disable-sandbox --manifest-cache local
binary="$(swift build --disable-sandbox --manifest-cache local --show-bin-path)/$process"

mkdir -p "$project/dist"
stage_dir="$(mktemp -d "$project/dist/.stage.XXXXXX")"
trap 'rm -rf "$stage_dir"' EXIT
staged_app="$stage_dir/近镜提词.app"
mkdir -p "$staged_app/Contents/MacOS" "$staged_app/Contents/Resources"
cp "$binary" "$staged_app/Contents/MacOS/$process"
cp "$project/Support/Info.plist" "$staged_app/Contents/Info.plist"
cp "$project/Support/AppIcon.icns" "$staged_app/Contents/Resources/AppIcon.icns"
/usr/bin/codesign --force --sign - "$staged_app"
/usr/bin/codesign --verify --strict "$staged_app"

if [[ "$mode" != --build ]]; then
  pkill -x "$process" >/dev/null 2>&1 || true
fi
if [[ -e "$app" ]]; then mv "$app" "$stage_dir/previous.app"; fi
if ! mv "$staged_app" "$app"; then
  if [[ -e "$stage_dir/previous.app" ]]; then mv "$stage_dir/previous.app" "$app"; fi
  exit 1
fi

# The workspace may be in a File Provider folder that adds Finder metadata to app bundles.
/usr/bin/xattr -d com.apple.FinderInfo "$app" 2>/dev/null || true
if ! /usr/bin/codesign --verify --strict "$app" 2>/dev/null; then
  /usr/bin/xattr -d com.apple.FinderInfo "$app" 2>/dev/null || true
  /usr/bin/codesign --verify --strict "$app"
fi

case "$mode" in
  --build) printf '%s\n' "$app" ;;
  --debug) /usr/bin/lldb -- "$app/Contents/MacOS/$process" ;;
  *)
    /usr/bin/open -n "$app"
    case "$mode" in
      --logs) /usr/bin/log stream --info --style compact --predicate 'process == "CueWindow"' ;;
      --telemetry) /usr/bin/log stream --info --style compact --predicate 'subsystem == "local.cuewindow.mandarin"' ;;
      --verify) sleep 1; pgrep -x "$process" ;;
    esac
    ;;
esac
