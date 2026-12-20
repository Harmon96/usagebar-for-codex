#!/usr/bin/env bash
set -euo pipefail

project_directory="$(cd "$(dirname "$0")/../.." && pwd)"
test_directory="$(mktemp -d "${TMPDIR:-/tmp}/usagebar-release-tests.XXXXXX")"
trap 'rm -rf "$test_directory"' EXIT
mkdir "$test_directory/bin" "$test_directory/candidate"
export PATH="$test_directory/bin:$PATH"
export GITHUB_REPOSITORY=example/usagebar
export GITHUB_SHA=0123456789abcdef0123456789abcdef01234567
export GITHUB_API_LOG="$test_directory/commands"
export MOCK_DRAFT="$test_directory/draft"
export MOCK_UPLOADED="$test_directory/uploaded"
export MOCK_RETURNS=ok
mkdir "$MOCK_UPLOADED"

candidate="$test_directory/candidate"
printf 'verified disk image fixture\n' > "$candidate/WorkshopCat.dmg"
digest() { shasum -a 256 "$1" | awk '{ print $1 }'; }
export MOCK_IMAGE_SHA
MOCK_IMAGE_SHA="$(digest "$candidate/WorkshopCat.dmg")"
printf '%s  WorkshopCat.dmg\n' "$MOCK_IMAGE_SHA" > "$candidate/WorkshopCat.dmg.sha256"
export MOCK_CHECKSUM_SHA
MOCK_CHECKSUM_SHA="$(digest "$candidate/WorkshopCat.dmg.sha256")"

cat > "$test_directory/bin/gh" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$GITHUB_API_LOG"
check_image() { [[ "$(shasum -a 256 "$1" | awk '{ print $1 }')" == "$MOCK_IMAGE_SHA" ]]; }
check_checksum() { [[ "$(shasum -a 256 "$1" | awk '{ print $1 }')" == "$MOCK_CHECKSUM_SHA" ]]; }
case "$1 $2" in
  'api repos/example/usagebar/commits/refs/tags/v1.2.3')
    if [[ "$MOCK_RETURNS" == moved-tag ]]; then
      printf '%040d\n' 0
    else
      printf '%s\n' "$GITHUB_SHA"
    fi
    ;;
  'release view')
    [[ -f "$MOCK_DRAFT" ]] || exit 1
    if [[ "$MOCK_RETURNS" == published ]]; then draft=false; else draft=true; fi
    printf '{"databaseId":123,"isDraft":%s}\n' "$draft"
    ;;
  'release create')
    [[ "$4" == WorkshopCat.dmg && "$5" == WorkshopCat.dmg.sha256 && " $* " == *' --draft '* && " $* " == *' --verify-tag '* ]] || exit 21
    check_image "$4" && check_checksum "$5" || exit 21
    touch "$MOCK_DRAFT"
    touch "$MOCK_UPLOADED/$4"
    if [[ "$MOCK_RETURNS" == partial-upload ]]; then
      echo 'Simulated partial upload' >&2
      exit 1
    fi
    touch "$MOCK_UPLOADED/$5"
    ;;
  'release upload')
    [[ "$3" == v1.2.3 && "$4" == WorkshopCat.dmg.sha256 && "$5" == --repo && "$#" == 6 ]] || exit 22
    [[ -f "$MOCK_UPLOADED/WorkshopCat.dmg" && ! -e "$MOCK_UPLOADED/$4" ]] && check_checksum "$4" || exit 22
    touch "$MOCK_UPLOADED/$4"
    ;;
  'api repos/example/usagebar/releases/123/assets')
    {
      if [[ -f "$MOCK_UPLOADED/WorkshopCat.dmg" ]]; then
        digest="$MOCK_IMAGE_SHA"
        if [[ "$MOCK_RETURNS" == mismatched-digest ]]; then digest="$(printf '%064d' 0)"; fi
        asset_state=uploaded
        if [[ "$MOCK_RETURNS" == starter-asset ]]; then asset_state=starter; fi
        printf '{"name":"WorkshopCat.dmg","state":"%s","digest":"sha256:%s"}\n' "$asset_state" "$digest"
      fi
      if [[ -f "$MOCK_UPLOADED/WorkshopCat.dmg.sha256" ]]; then
        printf '{"name":"WorkshopCat.dmg.sha256","state":"uploaded","digest":"sha256:%s"}\n' "$MOCK_CHECKSUM_SHA"
      fi
      if [[ "$MOCK_RETURNS" == extra-asset ]]; then
        printf '{"name":"unverified.dmg","state":"uploaded"}\n'
      fi
    } | jq -sc .
    ;;
  'api --method')
    [[ "$3" == PATCH && "$4" == repos/example/usagebar/releases/123 &&
      " $* " == *' draft=false '* && " $* " == *' prerelease=false '* && " $* " == *' make_latest=legacy '* ]] || exit 23
    printf 'https://example.invalid/release\n'
    ;;
  *)
    exit 24
    ;;
esac
MOCK
chmod +x "$test_directory/bin/gh"

publish() {
  bash "$project_directory/scripts/publish-release.sh" v1.2.3 "$candidate" "$1"
}
expect_failure() {
  local expected="$1"
  shift
  local output
  if output="$(publish "$@" 2>&1)" || [[ "$output" != *"$expected"* ]]; then
    printf 'Expected error containing %s, got %s\n' "$expected" "$output" >&2
    exit 1
  fi
}

expect_failure 'candidate digest changed' "$(printf '%064d' 0)"
[[ ! -e "$GITHUB_API_LOG" ]]

MOCK_RETURNS=moved-tag expect_failure 'tag no longer points' "$MOCK_IMAGE_SHA"
if grep -Eq 'release create|api --method PATCH' "$GITHUB_API_LOG"; then exit 1; fi

MOCK_RETURNS=partial-upload expect_failure 'Simulated partial upload' "$MOCK_IMAGE_SHA"
[[ -f "$MOCK_DRAFT" && -f "$MOCK_UPLOADED/WorkshopCat.dmg" && ! -e "$MOCK_UPLOADED/WorkshopCat.dmg.sha256" ]]

MOCK_RETURNS=mismatched-digest expect_failure "GitHub's digest does not match" "$MOCK_IMAGE_SHA"
MOCK_RETURNS=starter-asset expect_failure 'incomplete asset' "$MOCK_IMAGE_SHA"
MOCK_RETURNS=extra-asset expect_failure 'unexpected or duplicate' "$MOCK_IMAGE_SHA"
MOCK_RETURNS=published expect_failure 'already published' "$MOCK_IMAGE_SHA"
if grep -Eq 'release upload|api --method PATCH' "$GITHUB_API_LOG"; then exit 1; fi

# Reuse the already-verified DMG and upload only the missing checksum.
publish "$MOCK_IMAGE_SHA"
[[ -f "$MOCK_UPLOADED/WorkshopCat.dmg.sha256" ]]
[[ "$(grep -c '^release create' "$GITHUB_API_LOG")" == 1 ]]
[[ "$(grep -c '^release upload' "$GITHUB_API_LOG")" == 1 ]]
[[ "$(grep -c '^api --method PATCH' "$GITHUB_API_LOG")" == 1 ]]

printf 'Release publication checks passed.\n'
