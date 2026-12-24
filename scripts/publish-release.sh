#!/usr/bin/env bash
set -euo pipefail

fail() { printf '%s\n' "$*" >&2; exit 1; }

[[ $# == 3 ]] || fail "Usage: publish-release.sh vX.Y.Z CANDIDATE_DIR EXPECTED_SHA256"
release_tag="$1"
candidate_dir="$2"
expected_digest="$3"
: "${GITHUB_REPOSITORY:?Set GITHUB_REPOSITORY}"
: "${GITHUB_SHA:?Set GITHUB_SHA}"

[[ "$release_tag" =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || fail "Expected a stable tag vX.Y.Z."
[[ "$expected_digest" =~ ^[0-9a-f]{64}$ ]] || fail "Expected the verified candidate's SHA-256 digest."
[[ "$GITHUB_SHA" =~ ^[0-9a-f]{40}$ ]] || fail "Expected the verified candidate's commit SHA."

notes="$(cd "$(dirname "$0")/.." && pwd)/docs/releases/$release_tag.md"
if [[ -f "$notes" ]]; then notes_options=(--notes-file "$notes"); else notes_options=(--generate-notes); fi

cd "$candidate_dir"
image=WorkshopCat.dmg
checksum="$image.sha256"
for asset in "$image" "$checksum"; do
  [[ -f "$asset" && ! -L "$asset" ]] || fail "Missing regular candidate asset: $asset"
done

digest() { shasum -a 256 "$1" | awk '{ print $1 }'; }
[[ "$(digest "$image")" == "$expected_digest" ]] || fail "The candidate digest changed after verification."
cmp -s "$checksum" <(printf '%s  %s\n' "$expected_digest" "$image") || fail "The candidate checksum file does not match."
checksum_digest="$(digest "$checksum")"

verify_tag() {
  [[ "$(gh api "repos/$GITHUB_REPOSITORY/commits/refs/tags/$release_tag" --jq .sha)" == "$GITHUB_SHA" ]] ||
    fail "The release tag no longer points to the verified commit."
}
verify_tag

if ! release="$(gh release view "$release_tag" --repo "$GITHUB_REPOSITORY" --json databaseId,isDraft 2>/dev/null)"; then
  gh release create "$release_tag" "$image" "$checksum" --repo "$GITHUB_REPOSITORY" --verify-tag --draft \
    --title "작업실 고양이 $release_tag" "${notes_options[@]}"
  release="$(gh release view "$release_tag" --repo "$GITHUB_REPOSITORY" --json databaseId,isDraft)"
fi
release_id="$(jq -er '.databaseId | numbers' <<< "$release")"
[[ "$(jq -er '.isDraft | tostring' <<< "$release")" == true ]] || fail "The release is already published."

missing_assets=()
inspect_assets() {
  local assets asset state asset_digest target
  assets="$(gh api "repos/$GITHUB_REPOSITORY/releases/$release_id/assets")"
  jq -e --arg image "$image" --arg checksum "$checksum" '
    type == "array"
    and (map(.name) | length == (unique | length))
    and all(.[]; .name == $image or .name == $checksum)
  ' <<< "$assets" >/dev/null || fail "The draft has unexpected or duplicate candidate assets."

  missing_assets=()
  for asset in "$image" "$checksum"; do
    state="$(jq -r --arg name "$asset" '.[] | select(.name == $name) | .state' <<< "$assets")"
    if [[ -z "$state" ]]; then
      missing_assets+=("$asset")
      continue
    fi
    [[ "$state" == uploaded ]] || fail "GitHub has an incomplete asset: $asset"
    asset_digest="$(jq -r --arg name "$asset" '.[] | select(.name == $name) | .digest' <<< "$assets")"
    if [[ "$asset" == "$image" ]]; then target="$expected_digest"; else target="$checksum_digest"; fi
    [[ "$asset_digest" == "sha256:$target" ]] || fail "GitHub's digest does not match the candidate: $asset"
  done
}

inspect_assets
if (( ${#missing_assets[@]} > 0 )); then
  verify_tag
  gh release upload "$release_tag" "${missing_assets[@]}" --repo "$GITHUB_REPOSITORY"
  inspect_assets
  (( ${#missing_assets[@]} == 0 )) || fail "GitHub still has missing candidate assets."
fi

verify_tag
gh api --method PATCH "repos/$GITHUB_REPOSITORY/releases/$release_id" \
  -F draft=false -F prerelease=false -f make_latest=legacy --jq .html_url
