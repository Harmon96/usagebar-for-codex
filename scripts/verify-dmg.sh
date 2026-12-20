#!/bin/zsh
set -euo pipefail

mode=""
architecture=universal
version=""
expected_digest=""
image=""
typeset -a slices packaged_slices

fail() { print -u2 -- "$*"; exit 1; }

while (( $# > 0 )); do
  case "$1" in
    --local|--release)
      [[ -z "$mode" ]] || fail "Choose exactly one of --local and --release."
      mode="$1"
      shift
      ;;
    --arch|--version|--sha256)
      (( $# >= 2 )) && [[ -n "$2" && "$2" != --* ]] || fail "$1 requires a value."
      case "$1" in
        --arch) architecture="$2" ;;
        --version) version="$2" ;;
        --sha256) expected_digest="$2" ;;
      esac
      shift 2
      ;;
    -h|--help)
      print -- 'Usage: zsh scripts/verify-dmg.sh --local|--release [--arch native|arm64|x86_64|universal] [--version X.Y.Z] [--sha256 DIGEST] FILE.dmg'
      exit 0
      ;;
    -*)
      fail "Unknown option: $1"
      ;;
    *)
      [[ -z "$image" ]] || fail "Supply one disk image."
      image="${1:a}"
      shift
      ;;
  esac
done

[[ -n "$mode" ]] || fail "Choose --local or --release."
[[ "$image" == *.dmg && -f "$image" && ! -L "$image" ]] || fail "Supply a regular .dmg file."
if [[ -n "$expected_digest" ]]; then
  actual_digest="$(shasum -a 256 "$image" | awk '{ print $1 }')"
  [[ "$actual_digest" == "$expected_digest" ]] || fail "The disk image does not match the expected SHA-256."
fi
if [[ "$mode" == --release && "$architecture" != universal ]]; then
  fail "Release images must be Universal (arm64 and x86_64)."
fi

case "$architecture" in
  universal) slices=(arm64 x86_64) ;;
  native) slices=("$(uname -m)") ;;
  arm64|x86_64) slices=("$architecture") ;;
  *) fail "--arch must be native, arm64, x86_64, or universal." ;;
esac

hdiutil verify -quiet "$image"
developer_id='anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'
if [[ "$mode" == --release ]]; then
  codesign --verify --strict -R "= $developer_id" "$image" || fail "The disk image lacks a valid Developer ID Application signature."
  xcrun stapler validate "$image"
  spctl --assess --ignore-cache --type open --context context:primary-signature --verbose=2 "$image"
fi

temporary_directory="$(mktemp -d "${TMPDIR:-/tmp}/usagebar-verify-dmg.XXXXXX")"
mount_point="$temporary_directory/mount"
mounted=false
cleanup() {
  if "$mounted" && ! detach_image; then
    print -u2 -- "Could not detach $mount_point. Leaving $temporary_directory in place."
    return
  fi
  rmdir "$mount_point" "$temporary_directory"
}
detach_image() {
  hdiutil detach -quiet "$mount_point" || hdiutil detach -force -quiet "$mount_point"
}
trap cleanup EXIT
mkdir "$mount_point"
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mount_point" -quiet "$image"
mounted=true

app="$mount_point/작업실 고양이.app"
plist="$app/Contents/Info.plist"
executable="$app/Contents/MacOS/CodexUsageMenuBar"
[[ "$(readlink "$mount_point/Applications")" == /Applications ]] || fail "The disk image is missing the Applications link."
layout="$mount_point/.DS_Store"
background="$mount_point/.background/installer.tiff"
[[ -f "$layout" && ! -L "$layout" && -f "$background" && ! -L "$background" && -s "$background" ]] ||
  fail "The disk image is missing the Finder installer layout or background."
/usr/bin/python3 "${0:A:h}/finder-layout.py" --check "$layout" "${app:t}"
[[ -d "$app" && ! -L "$app" && -x "$executable" && ! -L "$executable" ]] || fail "The disk image is missing the 작업실 고양이 executable."
codesign --verify --deep --strict --all-architectures "$app"
if [[ "$mode" == --release ]]; then
  codesign --verify --strict --all-architectures -R "= $developer_id" "$app" || fail "The app lacks a valid Developer ID Application signature."
fi
[[ "$(plutil -extract CFBundleIdentifier raw -o - "$plist")" == app.usagebar.menubar ]] || fail "The bundle identifier is invalid."
[[ "$(plutil -extract CFBundleExecutable raw -o - "$plist")" == CodexUsageMenuBar ]] || fail "The bundle executable name is invalid."
[[ "$(plutil -extract CFBundleName raw -o - "$plist")" == '작업실 고양이' ]] || fail "The bundle name is invalid."
[[ "$(plutil -extract CFBundleDisplayName raw -o - "$plist")" == '작업실 고양이' ]] || fail "The bundle display name is invalid."
for resource in UsageBar.icns LICENSE THIRD_PARTY_NOTICES.md; do
  [[ -s "$app/Contents/Resources/$resource" ]] || fail "Missing bundle resource: $resource"
done

architectures="$(xcrun lipo -archs "$executable")"
packaged_slices=(${=architectures})
if ! xcrun lipo "$executable" -verify_arch "${slices[@]}" || (( ${#packaged_slices} != ${#slices} )); then
  fail "Expected executable architectures ${slices[*]}, found $architectures."
fi
minimum_system_version="$(plutil -extract LSMinimumSystemVersion raw -o - "$plist")"
for slice in "${slices[@]}"; do
  binary_minimum="$(xcrun vtool -arch "$slice" -show-build "$executable" | awk '$1 == "minos" { print $2 }')"
  [[ "$binary_minimum" == "$minimum_system_version" ]] || fail "$slice minimum macOS version ($binary_minimum) differs from Info.plist ($minimum_system_version)."
done

actual_version="$(plutil -extract CFBundleShortVersionString raw -o - "$plist")"
[[ -z "$version" || "$actual_version" == "$version" ]] || fail "Expected app version $version, found $actual_version."

# The packaged CLI path exercises runtime loading without launching a window or creating a usage cache.
if [[ " ${slices[*]} " == *" $(uname -m) "* ]]; then
  printf '{}\n' | "$executable" --capture-claude-usage
fi

detach_image
mounted=false
printf 'Verified %s version %s (%s, macOS %s+).\n' "${image:t}" "$actual_version" "$architectures" "$minimum_system_version"
