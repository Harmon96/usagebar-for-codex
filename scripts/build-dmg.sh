#!/bin/zsh
set -euo pipefail

script_directory="${0:A:h}"
project_directory="${script_directory:h}"
mode=""
architecture=universal
signing_identity=""
notary_profile=""
notary_keychain=""
version=""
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
    --arch|--version|--build-number|--sign-identity|--notary-profile|--notary-keychain)
      (( $# >= 2 )) && [[ -n "$2" && "$2" != --* ]] || fail "$1 requires a value."
      case "$1" in
        --arch) architecture="$2" ;;
        --version) version="$2"; app_options+=("$1" "$2") ;;
        --build-number) app_options+=("$1" "$2") ;;
        --sign-identity) signing_identity="$2" ;;
        --notary-profile) notary_profile="$2" ;;
        --notary-keychain) notary_keychain="$2" ;;
      esac
      shift 2
      ;;
    -h|--help)
      print -- 'Usage: zsh scripts/build-dmg.sh --local|--release [--arch native|arm64|x86_64|universal] [--version X.Y.Z] [--build-number N]'
      print -- 'Developer ID signing and notarization (--release): --sign-identity ID --notary-profile KEYCHAIN_PROFILE'
      print -- 'Use --notary-keychain FILE if the profile is in a custom keychain.'
      exit 0
      ;;
    *) fail "Unknown option: $1" ;;
  esac
done

case "$mode" in
  --release)
    [[ "$architecture" == universal ]] || fail "Release images must be Universal (arm64 and x86_64)."
    [[ -n "$signing_identity" && -n "$notary_profile" ]] || fail "--release requires --sign-identity and --notary-profile."
    xcrun --find notarytool >/dev/null
    xcrun --find stapler >/dev/null
    app_options+=(--sign-identity "$signing_identity")
    filename="UsageBar.dmg"
    ;;
  --local)
    [[ -z "$signing_identity" && -z "$notary_profile" && -z "$notary_keychain" ]] || fail "Signing and notarization options require --release."
    filename="UsageBar-local.dmg"
    ;;
  *) fail "Choose --local for an ad hoc build or --release for a notarized build." ;;
esac

output_directory="$project_directory/dist"
output="$output_directory/$filename"
[[ ! -L "$output" && (! -e "$output" || -f "$output") ]] || fail "Refusing to replace $output."
mkdir -p "$output_directory"
temporary_directory="$(mktemp -d "$output_directory/.usagebar-dmg.XXXXXX")"
cleanup() {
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
  notary_options=(--keychain-profile "$notary_profile")
  if [[ -n "$notary_keychain" ]]; then notary_options+=(--keychain "$notary_keychain"); fi
  printf 'Submitting %s to Apple for notarization\n' "$filename"
  if ! xcrun notarytool submit "$candidate" "${notary_options[@]}" --wait --timeout 30m \
    --output-format json >"$notarization"; then
    fail "Notary submission or validation did not complete."
  fi
  result="$(plutil -extract status raw -o - "$notarization")"
  if [[ "$result" != Accepted ]]; then
    submission="$(plutil -extract id raw -o - "$notarization" 2>/dev/null || true)"
    fail "Apple notarization status: $result. Submission ID: ${submission:-unavailable}."
  fi
  xcrun stapler staple "$candidate"
fi

verify_options=("$mode" --arch "$architecture")
if [[ -n "$version" ]]; then verify_options+=(--version "$version"); fi
zsh "$script_directory/verify-dmg.sh" "${verify_options[@]}" "$candidate"

[[ ! -L "$output" && (! -e "$output" || -f "$output") ]] || fail "Refusing to replace $output."
mv -f "$candidate" "$output"
printf 'Built %s\n' "$output"
