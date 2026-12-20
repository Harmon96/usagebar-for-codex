#!/bin/bash
set -euo pipefail
[[ $# == 2 ]] || {
  printf 'Usage: bash Tests/Distribution/smoke-installed-app.sh CANDIDATE.dmg PREVIEW.dmg\n' >&2
  exit 1
}
candidate_dmg=$1
previous_dmg=$2
fixture_dir="$(mktemp -d /private/tmp/usagebar-install-test.XXXXXX)"
mount_point="$fixture_dir/mount"
app_pid=
mounted=false

stop_app() {
  if [[ -n "$app_pid" ]]; then
    kill -TERM "$app_pid" 2>/dev/null || true
    wait "$app_pid" 2>/dev/null || true
    app_pid=
  fi
}

cleanup() {
  local status=$?
  stop_app
  if "$mounted" && ! hdiutil detach -quiet "$mount_point"; then status=1; fi
  if [[ "$status" == 0 ]]; then
    rm -rf "$fixture_dir"
  else
    printf 'Installed-app smoke test logs are in %s\n' "$fixture_dir" >&2
  fi
  exit "$status"
}
trap cleanup EXIT
mkdir -p "$mount_point" "$fixture_dir/new" "$fixture_dir/upgrade"

cat > "$fixture_dir/isolate.sb" <<'PROFILE'
(version 1)
(allow default)
(deny file-read* file-write* (subpath (param "USAGEBAR_QA_REAL_PROFILE")))
(deny network*)
(deny mach-lookup
  (global-name "com.apple.cfprefsd.agent")
  (global-name "com.apple.cfprefsd.daemon")
  (global-name "com.apple.cfprefsd.xpc.agent")
  (global-name "com.apple.cfprefsd.xpc.daemon"))
PROFILE

cat > "$fixture_dir/ProfileProbe.swift" <<'SWIFT'
import Darwin
import Foundation

if CommandLine.arguments.count == 1 {
  print(FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath().path)
} else {
  let fixture = URL(filePath: CommandLine.arguments[1]).resolvingSymlinksInPath()
  let realHome = CommandLine.arguments[2]
  let appSupport = URL.applicationSupportDirectory.resolvingSymlinksInPath()
  precondition(FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath().path == fixture.path)
  precondition(appSupport.path.hasPrefix(fixture.path + "/"))
  let realHomeDescriptor = open(realHome, O_RDONLY | O_DIRECTORY)
  precondition(realHomeDescriptor == -1 && (errno == EACCES || errno == EPERM))
}
SWIFT
xcrun swiftc "$fixture_dir/ProfileProbe.swift" -o "$fixture_dir/profile-probe"
real_profile="$(/usr/bin/env -i PATH=/usr/bin:/bin "$fixture_dir/profile-probe")"

install_dmg() {
  local dmg=$1 destination=$2
  hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mount_point" -quiet "$dmg"
  mounted=true
  [[ "$(readlink "$mount_point/Applications")" == /Applications ]]
  ditto "$mount_point/${destination##*/}" "$destination"
  codesign --verify --strict --all-architectures "$destination"
  hdiutil detach -quiet "$mount_point"
  mounted=false
}

setup_profile() {
  profile=$1
  local app_support="$profile/Library/Application Support/app.usagebar.menubar"
  legacy_database="$app_support/cats/collection.sqlite"
  current_database="$app_support/cats/v2/collection.sqlite"
  claude_cache="$app_support/claude-usage.json"
  mkdir -p "$profile/.local/bin" "$profile/.codex/sessions"
  isolated=(
    /usr/bin/sandbox-exec -D USAGEBAR_QA_REAL_PROFILE="$real_profile" -f "$fixture_dir/isolate.sb"
    /usr/bin/env -i PATH=/usr/bin:/bin CFFIXED_USER_HOME="$profile" CFPREFERENCES_AVOID_DAEMON=1
  )
  "${isolated[@]}" "$fixture_dir/profile-probe" "$profile" "$real_profile"
  cat > "$profile/.local/bin/codex" <<'CLI'
#!/bin/sh
set -eu
[ "$*" = "app-server --stdio" ]
IFS= read -r initialize
IFS= read -r initialized
IFS= read -r limits
case "$initialize $initialized $limits" in
  *'"method":"initialize"'*'"method":"initialized"'*'"method":"account/rateLimits/read"'*) ;;
  *) exit 3 ;;
esac
printf '%s\n' '{"id":1,"result":{"userAgent":"codex-cli/0.172.0"}}'
printf '%s\n' '{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":42,"windowDurationMins":10080,"resetsAt":2000000000},"secondary":{"usedPercent":100,"windowDurationMins":300,"resetsAt":2000000000}}}}'
printf 'answered\n' > "${0%/*}/quota-request"
if IFS= read -r extra; then exit 4; fi
CLI
  chmod 700 "$profile/.local/bin/codex"
}

launch_app() {
  local bundle=$1 name=$2
  app_log="$fixture_dir/$name.log"
  "${isolated[@]}" "$bundle/Contents/MacOS/CodexUsageMenuBar" \
    -codexExecutablePath "$profile/.local/bin/codex" -claudeUsageEnabled YES > "$app_log" 2>&1 &
  app_pid=$!
}

capture_claude_usage() {
  local bundle=$1 percentage=$2
  printf '{"rate_limits":{"seven_day":{"used_percentage":%d,"resets_at":2000000000}}}\n' "$percentage" |
    "${isolated[@]}" "$bundle/Contents/MacOS/CodexUsageMenuBar" --capture-claude-usage
  [[ "$(plutil -extract sevenDay.usedPercentage raw -o - "$claude_cache")" == "$percentage" ]]
}

state_value() {
  [[ -f "$database" ]] || return 1
  /usr/bin/sqlite3 -readonly -cmd '.timeout 150' "$database" \
    "SELECT $1 FROM state WHERE id = 1;" 2>/dev/null
}

await_value() {
  local expected=$1 sql=$2 result=
  for ((attempt = 0; attempt < 100; attempt++)); do
    result="$(state_value "$sql" || true)"
    [[ "$result" != "$expected" ]] || return 0
    kill -0 "$app_pid" 2>/dev/null || break
    sleep 0.15
  done
  printf 'Expected %s, observed %s\n' "$expected" "$result" >&2
  if [[ -f "$app_log" ]]; then tail -20 "$app_log" >&2; fi
  return 1
}

make_activity() {
  sleep 2
  local timestamp
  timestamp="$(/bin/date -u +%Y-%m-%dT%H:%M:%SZ)"
  cat > "$profile/.codex/sessions/rollout-qa.jsonl" <<JSON
{"type":"session_meta","timestamp":"$timestamp","payload":{"id":"qa-session"}}
{"type":"turn_context","timestamp":"$timestamp","payload":{"turn_id":"qa-first-cat","model":"qa-mock"}}
{"type":"event_msg","timestamp":"$timestamp","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":580000,"output_tokens":20000},"last_token_usage":{"input_tokens":580000,"output_tokens":20000}}}}
{"type":"token_usage_record","timestamp":"$timestamp","payload":{"thread_id":"qa-session","turn_id":"qa-first-cat","response_id":"qa-no-usage","usage":{"input_tokens":0,"output_tokens":0}}}
JSON
}

phase="json_extract(payload, '$.phase')"
progress="json_extract(payload, '$.progress')"
enabled="json_extract(payload, '$.enabled')"
pet="json_extract(payload, '$.activeID')"
daily="json_extract(payload, '$.daily[0].tokens')"
last_scan="json_extract(payload, '$.lastScan')"

candidate_app="$fixture_dir/new/작업실 고양이.app"
previous_app="$fixture_dir/upgrade/UsageBar.app"
upgraded_app="$fixture_dir/upgrade/작업실 고양이.app"
install_dmg "$candidate_dmg" "$candidate_app"
install_dmg "$previous_dmg" "$previous_app"
setup_profile "$fixture_dir/first-profile"
database=$current_database
launch_app "$candidate_app" fresh
await_value 1 "$enabled"
await_value box "$phase"
[[ -z "$(state_value "$pet")" ]]
make_activity
stop_app
launch_app "$candidate_app" fresh-first-cat
await_value kitten "$phase"
await_value 100000 "$progress"
await_value 600000 "$daily"
[[ -n "$(state_value "$pet")" ]]
[[ -s "$profile/.local/bin/quota-request" ]]
printf 'Fresh install started the collection, queried Codex quota, and earned the first cat from 600000 tokens.\n'
capture_claude_usage "$candidate_app" 30
printf 'Installed binary captured mock Claude usage in the isolated profile.\n'
stop_app

setup_profile "$fixture_dir/upgrade-profile"
database=$legacy_database
launch_app "$previous_app" preview
await_value 1 "$enabled"
await_value box "$phase"
make_activity
# A valid modern record is counted by the prior release. Keep the uncreditable fixture above for the fresh-install case.
sed -i '' 's/"input_tokens":0,"output_tokens":0/"input_tokens":580000,"output_tokens":20000/' \
  "$profile/.codex/sessions/rollout-qa.jsonl"
stop_app
launch_app "$previous_app" preview-first-cat
await_value kitten "$phase"
await_value 100000 "$progress"
await_value 600000 "$daily"
previous_pet="$(state_value "$pet")"
previous_scan="$(state_value "$last_scan")"
[[ -n "$previous_pet" && -n "$previous_scan" ]]
capture_claude_usage "$previous_app" 30
stop_app

# Seed supported collection settings in the fixture created by the previous app.
# The isolated native launch has no access to the host's preferences daemon.
/usr/bin/sqlite3 "$database" \
  "UPDATE state SET payload = CAST(json_set(CAST(payload AS TEXT), '$.difficulty', 200, '$.display', 'catOnly') AS BLOB) WHERE id = 1;"
mv "$previous_app" "$fixture_dir/UsageBar-preview.app"
install_dmg "$candidate_dmg" "$upgraded_app"
database=$current_database
launch_app "$upgraded_app" upgrade
await_value "$previous_pet" "$pet"
await_value 1 "json_extract(payload, '$.lastScan') > $previous_scan"
await_value 100000 "$progress"
await_value 600000 "$daily"
[[ "$(state_value "json_array_length(payload, '$.pets')")" == 1 ]]
await_value 200 "json_extract(payload, '$.difficulty')"
await_value catOnly "json_extract(payload, '$.display')"
[[ "$(plutil -extract sevenDay.usedPercentage raw -o - "$claude_cache")" == 30 ]]
capture_claude_usage "$upgraded_app" 45
printf 'The renamed app preserved the cat identity, progress, collection settings, and token totals, and captured Claude usage in the existing cache.\n'
stop_app

# Reopening the public preview must leave the upgraded collection and its progress intact.
database=$legacy_database
/usr/bin/sqlite3 "$database" \
  "UPDATE state SET payload = CAST(json_set(CAST(payload AS TEXT), '$.progress', 4242) AS BLOB) WHERE id = 1;"
launch_app "$fixture_dir/UsageBar-preview.app" reopen-preview
await_value 4242 "$progress"
await_value 1 "json_extract(payload, '$.lastScan') > $previous_scan"
stop_app
database=$current_database
launch_app "$upgraded_app" reopen-upgrade
await_value "$previous_pet" "$pet"
await_value 100000 "$progress"
stop_app
printf 'Reopening the preview left the upgraded collection intact.\n'

backup="$(dirname "$database")/Backups/manual-smoke.sqlite"
mkdir -p "$(dirname "$backup")"
/usr/bin/sqlite3 -readonly "$database" ".backup \"$backup\""
mv "$database" "$fixture_dir/before-recovery.sqlite"
launch_app "$upgraded_app" recovery
await_value "$previous_pet" "$pet"
await_value 100000 "$progress"
await_value 600000 "$daily"
printf 'Installed candidate restored the missing collection from the newest usable backup.\n'
stop_app
