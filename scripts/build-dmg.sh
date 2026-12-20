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
app_name='작업실 고양이'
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
    filename="WorkshopCat.dmg"
    ;;
  --local)
    [[ -z "$signing_identity" && -z "$notary_profile" && -z "$notary_keychain" ]] || fail "Signing and notarization options require --release."
    filename="WorkshopCat-local.dmg"
    ;;
  *) fail "Choose --local for an ad hoc build or --release for a notarized build." ;;
esac

output_directory="$project_directory/dist"
output="$output_directory/$filename"
[[ ! -L "$output" && (! -e "$output" || -f "$output") ]] || fail "Refusing to replace $output."
mkdir -p "$output_directory"
temporary_directory="$(mktemp -d "$output_directory/.usagebar-dmg.XXXXXX")"
# Finder embeds both the backing image and mount paths in its background alias.
# Keep them out of the source checkout so the image carries no home directory path.
image_directory=""
mounted=false
cleanup() {
  if "$mounted" && ! hdiutil detach -quiet "$mount_point"; then
    print -u2 -- "Could not detach $mount_point. Leaving the temporary disk image in place."
    return
  fi
  if [[ -n "$image_directory" ]]; then rm -rf "$image_directory"; fi
  rm -rf "$temporary_directory"
}
trap cleanup EXIT

image_directory="$(mktemp -d /private/tmp/workshop-cat-dmg.XXXXXX)"
mount_point="$image_directory/mount"
writable_image="$image_directory/writable.dmg"
contents="$temporary_directory/contents"
candidate="$temporary_directory/$filename"
mkdir -p "$contents/.background" "$mount_point"
zsh "$script_directory/build-app.sh" --arch "$architecture" --output "$contents/$app_name.app" "${app_options[@]}"
ln -s /Applications "$contents/Applications"
cp "$project_directory/Resources/Installer/installer.tiff" "$contents/.background/installer.tiff"
printf 'Creating %s\n' "$filename"
hdiutil create -quiet -format UDRW -fs HFS+ -volname "$app_name" -srcfolder "$contents" "$writable_image"
hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$mount_point" "$writable_image"
mounted=true
/usr/bin/python3 "$script_directory/finder-layout.py" "$mount_point" "$app_name.app"
hdiutil detach -quiet "$mount_point"
mounted=false
hdiutil convert -quiet "$writable_image" -format UDZO -o "$candidate"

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

(
  cd "$temporary_directory"
  shasum -a 256 "$filename" > "$filename.sha256"
  # Serialize the two renames even when another build finishes at the same time.
  /usr/bin/lockf 9
  for destination in "$output" "$output.sha256"; do
    [[ ! -L "$destination" && (! -e "$destination" || -f "$destination") ]] || fail "Refusing to replace $destination."
  done
  # A cancelled build must never leave the previous digest beside a different image.
  if [[ -f "$output.sha256" ]]; then mv "$output.sha256" previous.sha256; fi
  if ! mv -f "$filename" "$output"; then
    if [[ -f previous.sha256 ]]; then mv previous.sha256 "$output.sha256"; fi
    fail "Could not publish $output."
  fi
  mv -f "$filename.sha256" "$output.sha256"
) 9<"$output_directory"
printf 'Built %s and %s.sha256\n' "$output" "$output"
