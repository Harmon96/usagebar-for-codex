#!/bin/zsh
set -euo pipefail

script_directory="${0:A:h}"
project_directory="${script_directory:h}"
mode=""
architecture=universal
signing_identity=""
notary_profile=""
typeset -a app_options
app_options=()

fail() { print -u2 -- "$*"; exit 1; }

while (( $# > 0 )); do
  case "$1" in
    --local|--release)
      [[ -z "$mode" ]] || fail "Choose exactly one of --local and --release."
      mode="$1"
      shift
      ;;
    --arch|--version|--build-number|--sign-identity|--notary-profile)
      (( $# >= 2 )) && [[ -n "$2" && "$2" != --* ]] || fail "$1 requires a value."
      case "$1" in
        --arch) architecture="$2" ;;
        --version|--build-number) app_options+=("$1" "$2") ;;
        --sign-identity) signing_identity="$2" ;;
        --notary-profile) notary_profile="$2" ;;
      esac
      shift 2
      ;;
    -h|--help)
      print -- 'Usage: zsh scripts/build-dmg.sh --local|--release [--arch native|arm64|x86_64|universal] [--version X.Y.Z] [--build-number N]'
      print -- 'Developer ID signing and notarization (--release): --sign-identity ID --notary-profile KEYCHAIN_PROFILE'
      exit 0
      ;;
    *) fail "Unknown option: $1" ;;
  esac
done

case "$mode" in
  --release)
    [[ -n "$signing_identity" && -n "$notary_profile" ]] || fail "--release requires --sign-identity and --notary-profile."
    xcrun --find notarytool >/dev/null
    xcrun --find stapler >/dev/null
    app_options+=(--sign-identity "$signing_identity")
    filename="UsageBar.dmg"
    ;;
  --local)
    [[ -z "$signing_identity" && -z "$notary_profile" ]] || fail "Signing and notarization options require --release."
    filename="UsageBar-local.dmg"
    ;;
  *) fail "Choose --local for an ad hoc build or --release for a notarized build." ;;
esac

output_directory="$project_directory/dist"
output="$output_directory/$filename"
[[ ! -L "$output" && (! -e "$output" || -f "$output") ]] || fail "Refusing to replace $output."
mkdir -p "$output_directory"
temporary_directory="$(mktemp -d "$output_directory/.usagebar-dmg.XXXXXX")"
mount_point="$temporary_directory/mount"
mounted=false
cleanup() {
  if "$mounted" && ! hdiutil detach -quiet "$mount_point"; then
    print -u2 -- "Could not detach $mount_point. Leaving $temporary_directory in place."
    return
  fi
  rm -rf "$temporary_directory"
}
trap cleanup EXIT

contents="$temporary_directory/contents"
candidate="$temporary_directory/$filename"
mkdir "$contents"
zsh "$script_directory/build-app.sh" --arch "$architecture" --output "$contents/UsageBar.app" "${app_options[@]}"
ln -s /Applications "$contents/Applications"
printf 'Creating %s\n' "$filename"
hdiutil create -quiet -format UDZO -fs HFS+ -volname UsageBar -srcfolder "$contents" "$candidate"

if [[ "$mode" == --release ]]; then
  codesign --sign "$signing_identity" --timestamp --identifier app.usagebar.menubar.disk-image "$candidate"
  notarization="$temporary_directory/notarization.json"
  printf 'Submitting %s to Apple for notarization\n' "$filename"
  if ! xcrun notarytool submit "$candidate" --keychain-profile "$notary_profile" --wait --timeout 30m \
    --output-format json >"$notarization"; then
    fail "Notary submission or validation did not complete."
  fi
  result="$(plutil -extract status raw -o - "$notarization")"
  if [[ "$result" != Accepted ]]; then
    submission="$(plutil -extract id raw -o - "$notarization" 2>/dev/null || true)"
    fail "Apple notarization status: $result. Submission ID: ${submission:-unavailable}."
  fi
  xcrun stapler staple "$candidate"
  xcrun stapler validate "$candidate"
  codesign --verify --strict "$candidate"
  spctl --assess --type open --context context:primary-signature --verbose=2 "$candidate"
fi

hdiutil verify -quiet "$candidate"
mkdir "$mount_point"
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mount_point" -quiet "$candidate"
mounted=true
mounted_app="$mount_point/UsageBar.app"
app_executable="Contents/MacOS/CodexUsageMenuBar"
[[ "$(readlink "$mount_point/Applications")" == /Applications ]] || fail "The disk image is missing the Applications link."
[[ -x "$mounted_app/$app_executable" ]] || fail "The disk image is missing the UsageBar executable."
codesign --verify --deep --strict --all-architectures "$mounted_app"
source_architectures="$(xcrun lipo -archs "$contents/UsageBar.app/$app_executable")"
packaged_architectures="$(xcrun lipo -archs "$mounted_app/$app_executable")"
[[ "$source_architectures" == "$packaged_architectures" ]] || fail "The disk image contains different executable architectures."
printf 'Verified %s (%s) and the Applications link\n' "$filename" "$packaged_architectures"
hdiutil detach -quiet "$mount_point"
mounted=false

[[ ! -L "$output" && (! -e "$output" || -f "$output") ]] || fail "Refusing to replace $output."
mv -f "$candidate" "$output"
printf 'Built %s\n' "$output"
