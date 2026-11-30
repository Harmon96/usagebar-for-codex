#!/bin/zsh
set -euo pipefail

script_directory="${0:A:h}"
project_directory="${script_directory:h}"
app_directory="${project_directory}/dist/CodexUsageMenuBar.app"
architecture=native
version=""
build_number=""
signing_identity=""
replace_existing=true

fail() { print -u2 -- "$*"; exit 1; }

while (( $# > 0 )); do
  case "$1" in
    --arch|--version|--build-number|--sign-identity|--output)
      (( $# >= 2 )) && [[ -n "$2" && "$2" != --* ]] || fail "$1 requires a value."
      case "$1" in
        --arch) architecture="$2" ;;
        --version) version="$2" ;;
        --build-number) build_number="$2" ;;
        --sign-identity) signing_identity="$2" ;;
        --output) app_directory="${2:a}"; replace_existing=false ;;
      esac
      shift 2
      ;;
    -h|--help)
      print -- 'Usage: zsh scripts/build-app.sh [--arch native|arm64|x86_64|universal] [--version X.Y.Z] [--build-number N] [--sign-identity ID] [--output PATH.app]'
      exit 0
      ;;
    *) fail "Unknown option: $1" ;;
  esac
done

version_pattern='^[0-9]+\.[0-9]+\.[0-9]+$'
build_pattern='^[1-9][0-9]*$'
[[ -z "$version" || "$version" =~ $version_pattern ]] || fail "--version must be X.Y.Z."
[[ -z "$build_number" || "$build_number" =~ $build_pattern ]] || fail "--build-number must be a positive integer."
[[ "$app_directory" == *.app ]] || fail "--output must end in .app."
if [[ -L "$app_directory" || (-e "$app_directory" && ("$replace_existing" == false || ! -d "$app_directory")) ]]; then
  fail "Refusing to replace $app_directory."
fi

typeset -a architectures build_options executables
case "$architecture" in
  native) architectures=("$(uname -m)") ;;
  arm64|x86_64) architectures=("$architecture") ;;
  universal) architectures=(arm64 x86_64) ;;
  *) fail "--arch must be native, arm64, x86_64, or universal." ;;
esac

if [[ -n "$signing_identity" ]]; then
  if ! signing_fingerprint="$(
    security find-identity -v -p codesigning | awk -v requested="$signing_identity" '
      / "Developer ID Application: .+"$/ {
        name = substr($0, index($0, "\"") + 1)
        sub(/"$/, "", name)
        if (name == requested || $2 == toupper(requested)) {
          print $2
          matched++
        }
      }
      END { if (matched != 1) exit 1 }
    '
  )"; then
    fail "No unique, valid Developer ID Application identity matched. Use the full name or SHA-1 fingerprint from security find-identity -v -p codesigning."
  fi
fi

output_directory="${app_directory:h}"
mkdir -p "$output_directory"
temporary_directory="$(mktemp -d "$output_directory/.usagebar-app.XXXXXX")"
staged_app_directory="$temporary_directory/${app_directory:t}"
previous_app_directory="$temporary_directory/previous.app"

cleanup() {
  rm -rf "$temporary_directory"
}
trap cleanup EXIT

cd "$project_directory"
for slice in "${architectures[@]}"; do
  build_options=(--configuration release --product CodexUsageMenuBar)
  if [[ "$architecture" != native ]]; then
    build_options+=(--arch "$slice")
  fi
  swift build "${build_options[@]}"
  binary_directory="$(swift build "${build_options[@]}" --show-bin-path)"
  executables+=("$binary_directory/CodexUsageMenuBar")
done

mkdir -p "$staged_app_directory/Contents/MacOS" "$staged_app_directory/Contents/Resources"
executable="$staged_app_directory/Contents/MacOS/CodexUsageMenuBar"
if (( ${#executables} == 1 )); then
  cp "$executables[1]" "$executable"
else
  xcrun lipo -create "${executables[@]}" -output "$executable"
fi
xcrun lipo "$executable" -verify_arch "${architectures[@]}"

plist="$staged_app_directory/Contents/Info.plist"
cp "$project_directory/Resources/Info.plist" "$plist"
cp "$project_directory/Resources/UsageBar.icns" "$project_directory/LICENSE" \
  "$project_directory/THIRD_PARTY_NOTICES.md" "$staged_app_directory/Contents/Resources/"
if [[ -n "$version" ]]; then plutil -replace CFBundleShortVersionString -string "$version" "$plist"; fi
if [[ -n "$build_number" ]]; then plutil -replace CFBundleVersion -string "$build_number" "$plist"; fi
plutil -lint "$plist" >/dev/null

if [[ -n "$signing_identity" ]]; then
  codesign --force --sign "$signing_fingerprint" --timestamp --options runtime "$staged_app_directory"
else
  codesign --force --sign - "$staged_app_directory"
fi
codesign --verify --deep --strict --all-architectures "$staged_app_directory"

if [[ -L "$app_directory" || (-e "$app_directory" && ("$replace_existing" == false || ! -d "$app_directory")) ]]; then
  fail "Refusing to replace $app_directory."
fi
if [[ -d "$app_directory" ]]; then mv "$app_directory" "$previous_app_directory"; fi
if ! mv "$staged_app_directory" "$app_directory"; then
  if [[ -d "$previous_app_directory" ]]; then mv "$previous_app_directory" "$app_directory"; fi
  fail "Could not move the built app to $app_directory."
fi

printf 'Built %s\n' "$app_directory"
