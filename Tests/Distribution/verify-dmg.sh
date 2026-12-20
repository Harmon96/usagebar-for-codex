#!/bin/zsh
set -euo pipefail

project_directory="${0:A:h:h:h}"
verify="$project_directory/scripts/verify-dmg.sh"
build="$project_directory/scripts/build-dmg.sh"
[[ $# == 1 ]] || { print -u2 -- "Usage: $0 LOCAL_UNIVERSAL_DMG"; exit 1; }
image="${1:a}"
temporary_directory="$(mktemp -d "${TMPDIR:-/tmp}/usagebar-dmg-tests.XXXXXX")"
mount_point="$temporary_directory/mount"
mounted=false
cleanup() {
  if "$mounted" && ! detach_image; then
    print -u2 -- "Could not detach $mount_point. Leaving $temporary_directory in place."
    return
  fi
  rm -rf "$temporary_directory"
}
detach_image() {
  hdiutil detach -quiet "$mount_point" || hdiutil detach -force -quiet "$mount_point"
}
trap cleanup EXIT

expect_failure() {
  local expected="$1"
  shift
  local output
  if output="$("$@" 2>&1)"; then
    print -u2 -- "Expected failure: $*"
    exit 1
  fi
  if [[ "$output" != *"$expected"* ]]; then
    print -u2 -- "Expected error containing '$expected', got: $output"
    exit 1
  fi
}

image_digest="$(shasum -a 256 "$image" | awk '{ print $1 }')"
cmp -s "$image.sha256" <(printf '%s  %s\n' "$image_digest" "${image:t}") || {
  print -u2 -- "The built checksum does not match the disk image and its filename."
  exit 1
}
zsh "$verify" --local --sha256 "$image_digest" "$image"
expect_failure 'does not match the expected SHA-256' zsh "$verify" --local --sha256 "$(printf '%064d' 0)" "$image"
expect_failure 'Expected app version 99.99.99' zsh "$verify" --local --version 99.99.99 "$image"
expect_failure 'lacks a valid Developer ID Application signature' zsh "$verify" --release "$image"
ad_hoc_image="$temporary_directory/ad-hoc.dmg"
cp "$image" "$ad_hoc_image"
codesign --force --sign - --identifier app.usagebar.menubar.disk-image "$ad_hoc_image"
codesign --verify --strict "$ad_hoc_image"
expect_failure 'lacks a valid Developer ID Application signature' zsh "$verify" --release "$ad_hoc_image"
expect_failure 'Release images must be Universal' zsh "$build" --release --arch arm64
expect_failure 'requires --sign-identity and --notary-profile' zsh "$build" --release

mkdir "$mount_point" "$temporary_directory/contents"
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mount_point" -quiet "$image"
mounted=true
app="$temporary_directory/contents/작업실 고양이.app"
ditto "$mount_point/작업실 고양이.app" "$app"
cp "$mount_point/.DS_Store" "$temporary_directory/finder-layout"
cmp "$mount_point/.background/installer.tiff" "$project_directory/Resources/Installer/installer.tiff"
cp "$mount_point/.background/installer.tiff" "$temporary_directory/background.tiff"
detach_image
mounted=false

# Move the Applications icon away from its drop target in the installer artwork.
wrong_icon="$temporary_directory/wrong-icon-location"
python3 - "$temporary_directory/finder-layout" "$wrong_icon" <<'PYTHON'
from pathlib import Path
import sys

data = bytearray(Path(sys.argv[1]).read_bytes())
record = "Applications".encode("utf-16-be") + b"Ilocblob"
position = data.index(record) + len(record) + 4  # Skip the blob size.
data[position:position + 4] = bytes(4)
Path(sys.argv[2]).write_bytes(data)
PYTHON
expect_failure 'Incorrect Finder icon location for Applications' \
  /usr/bin/python3 "$project_directory/scripts/finder-layout.py" --check "$wrong_icon" '작업실 고양이.app'

bad_layout="$temporary_directory/no-applications-link.dmg"
hdiutil create -quiet -format UDZO -fs HFS+ -srcfolder "$temporary_directory/contents" "$bad_layout"
expect_failure 'missing the Applications link' zsh "$verify" --local "$bad_layout"

ln -s /Applications "$temporary_directory/contents/Applications"
cp "$temporary_directory/finder-layout" "$temporary_directory/contents/.DS_Store"
missing_background="$temporary_directory/no-background.dmg"
hdiutil create -quiet -format UDZO -fs HFS+ -srcfolder "$temporary_directory/contents" "$missing_background"
expect_failure 'missing the Finder installer layout or background' zsh "$verify" --local "$missing_background"

mkdir "$temporary_directory/contents/.background"
cp "$temporary_directory/background.tiff" "$temporary_directory/contents/.background/installer.tiff"
executable="$app/Contents/MacOS/CodexUsageMenuBar"
native_arch="$(uname -m)"
xcrun lipo -thin "$native_arch" "$executable" -output "$temporary_directory/CodexUsageMenuBar"
mv "$temporary_directory/CodexUsageMenuBar" "$executable"
chmod +x "$executable"
codesign --force --sign - "$app"
thin_image="$temporary_directory/native.dmg"
hdiutil create -quiet -format UDZO -fs HFS+ -srcfolder "$temporary_directory/contents" "$thin_image"
zsh "$verify" --local --arch "$native_arch" "$thin_image"
expect_failure 'Expected executable architectures arm64 x86_64' zsh "$verify" --local "$thin_image"

print -- 'Disk image verification checks passed.'
