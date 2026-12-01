#!/usr/bin/env bash
# Check that the deployed `lanes` profile is actually the one DSH composes.
#
#   ./setup/verify-deploy.sh                  # compose the live profile, expect lanes
#   ./setup/verify-deploy.sh --patch FILE     # compose FILE instead of the live patch (check only)
#   ./setup/verify-deploy.sh --post           # this session, else the newest user session
#   ./setup/verify-deploy.sh --post --session DIR
#
# The live check copies the profile under /tmp and runs `dsh --dump-config`, so
# it never writes to the live profile. The post check reads a session log with
# zstd: it takes the effective preset (the last `agent-preset/selected`, else
# the creation header), requires the session's first request to be newer than
# the live patch, and checks the tools that request mounted.
set -euo pipefail

workspace=${DSH_WORKSPACE:-$PWD}
dsh_home=${DSH_HOME:-"$HOME/.dsh"}
profile_dir=$dsh_home/profiles/web
dsh_bin=${DSH_BIN:-"$(command -v dsh || true)"}
mode=pre
patch_override=
session_dir=

usage() {
    sed -n '2,/^set -euo pipefail$/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
}

fail() {
    printf 'FAIL: %s\n' "$*" >&2
    exit 1
}

pass() {
    printf 'PASS: %s\n' "$*"
}

# Succeed when FILE holds a row for WANT_ID that is named WANT_NAME and is not
# disabled. Both fields are matched, so a renamed or disabled plugin cannot
# satisfy a check that only looked at the id. `dsh --dump-config` does not
# evaluate `!!js` expressions, so any value but a literal `false` counts as
# disabled: the checks fail closed instead of blessing an expression they cannot
# evaluate.
row_named() {
    local file=$1 want_id=$2 want_name=$3
    awk -v want_id="$want_id" -v want_name="$want_name" '
        $0 ~ ("^[[:space:]]*- id: " want_id "$") {
            match($0, /^[[:space:]]*/)
            ind = substr($0, 1, RLENGTH)
            row = 1
            next
        }
        row && /^[[:space:]]*- id: / { row = 0 }
        row && $0 == (ind "  name: '\''" want_name "'\''") { named = 1 }
        row && $0 ~ ("^" ind "  disabled:") && $0 !~ /: false$/ { off = 1 }
        END { exit (named && !off) ? 0 : 1 }
    ' "$file"
}

# Succeed when the row for WANT_ID has no honouring `disabled:` key.
row_enabled() {
    local file=$1 want_id=$2
    awk -v want_id="$want_id" '
        $0 ~ ("^[[:space:]]*- id: " want_id "$") {
            match($0, /^[[:space:]]*/)
            ind = substr($0, 1, RLENGTH)
            row = 1
            next
        }
        row && /^[[:space:]]*- id: / { row = 0 }
        row && $0 ~ ("^" ind "  disabled:") && $0 !~ /: false$/ { off = 1 }
        END { exit off ? 1 : 0 }
    ' "$file"
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --patch) patch_override=${2:?missing value for --patch}; shift 2 ;;
        --post) mode=post; shift ;;
        --session) session_dir=${2:?missing value for --session}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; fail "unknown argument: $1" ;;
    esac
done

if [ "$mode" = post ] && [ -n "$patch_override" ]; then
    fail "--patch applies to the live check; --post always checks the live patch"
fi

check_profile() {
    [ -n "$dsh_bin" ] || fail "dsh is not on PATH"
    [ -d "$profile_dir" ] || fail "profile not found: $profile_dir"

    workdir=$(mktemp -d)
    trap 'rm -rf -- "${workdir:-}"' EXIT
    tmp=$workdir

    mkdir -p "$tmp/profiles"
    cp -a -- "$profile_dir" "$tmp/profiles/web"
    if [ -n "$patch_override" ]; then
        [ -f "$patch_override" ] || fail "no such patch: $patch_override"
        rm -f -- "$tmp/profiles/web/cordis.patch.yml"
        cp -- "$patch_override" "$tmp/profiles/web/cordis.patch.yml"
    fi

    DSH_HOME=$tmp "$dsh_bin" --profile web --dump-config \
        > "$tmp/dump.yml" 2> "$tmp/dump.err" \
        || { cat -- "$tmp/dump.err" >&2; fail "dsh --dump-config failed"; }
    [ -s "$tmp/dump.yml" ] || fail "dsh --dump-config produced no output"
    if [ -s "$tmp/dump.err" ]; then
        printf 'INFO: dsh warnings:\n'
        sed 's/^/  /' "$tmp/dump.err"
    fi

    awk '
        /^- id: agent-preset-registry$/ { in_registry = 1; next }
        in_registry && /^- / { exit }
        in_registry && /^    default: lanes$/ { found = 1 }
        in_registry && /^    selectedDefault:/ { selected = $2 }
        END { exit (found && (selected == "" || selected == "lanes")) ? 0 : 1 }
    ' "$tmp/dump.yml" \
        || fail "registry default is not lanes"
    pass "registry default is lanes"

    if awk '
        /^- id: agent-preset-registry$/ { in_registry = 1; next }
        in_registry && /^- / { exit }
        in_registry && /^  disabled:/ && $0 !~ /: false$/ { disabled = 1 }
        END { exit disabled ? 0 : 1 }
    ' "$tmp/dump.yml"; then
        fail "agent-preset-registry is disabled in the composed profile"
    fi
    row_named "$tmp/dump.yml" agent-preset-registry "@deepseek-ai/dsh-agent-preset-registry" \
        || fail "agent-preset-registry is missing or renamed"
    pass "agent-preset-registry is enabled and named"

    local count
    count=$(grep -c '^- id: preset-lanes$' "$tmp/dump.yml" || true)
    [ "$count" -eq 1 ] || fail "expected exactly one preset-lanes entry, found $count"
    pass "exactly one preset-lanes entry"

    awk '
        /^- id: preset-lanes$/ { in_lanes = 1; print; next }
        in_lanes && /^- / { exit }
        in_lanes { print }
    ' "$tmp/dump.yml" > "$tmp/lanes.yml"

    row_enabled "$tmp/lanes.yml" preset-lanes \
        || fail "preset-lanes is disabled in the composed profile"
    row_named "$tmp/lanes.yml" preset-lanes "@deepseek-ai/dsh-agent-preset" \
        || fail "preset-lanes is missing or renamed"
    pass "preset-lanes is enabled"

    grep -Eq '^    id: lanes$' "$tmp/lanes.yml" \
        || fail "preset-lanes no longer declares the preset id 'lanes'"
    pass "preset-lanes declares id lanes"

    if grep -Eq '^[[:space:]]+- id: (tool-subagent|tool-subagent-fork|workflow-ptc|tool-workflow)$' "$tmp/lanes.yml" \
        || grep -Eq "^[[:space:]]+name: '(@deepseek-ai/dsh-tool-subagent|@deepseek-ai/dsh-tool-subagent-fork|@deepseek-ai/dsh-workflow-ptc|@deepseek-ai/dsh-tool-workflow)'\$" "$tmp/lanes.yml"; then
        fail "lanes re-adds one of the built-in delegation plugins"
    fi
    if awk '
        function flush() {
            if (id != "" && enabled && name ~ /dsh-(tool-subagent|tool-workflow|workflow-ptc).$/) print id
            id = ""; name = ""; enabled = 1
        }
        /^- id: / { flush(); id = substr($0, 7); next }
        /^  name: / { name = $0; next }
        /^  disabled:/ && $0 !~ /: false$/ { enabled = 0 }
        END { flush() }
    ' "$tmp/dump.yml" | grep -q .; then
        fail "a built-in delegation plugin is enabled at profile scope"
    fi
    pass "no built-in delegation rows in lanes"

    row_enabled "$tmp/lanes.yml" delegation \
        || fail "the delegation group inside lanes is disabled"
    row_named "$tmp/lanes.yml" tool-subagent-control "@deepseek-ai/dsh-tool-subagent-control" \
        || fail "lanes is missing an enabled tool-subagent-control"
    # DSH 0.2.2-rc.1 ships list_agents inside the base control plugin, so the
    # separate row is optional; if a profile still carries one, it must be intact.
    if grep -Eq '^[[:space:]]+- id: tool-subagent-list-agents$' "$tmp/lanes.yml"; then
        row_named "$tmp/lanes.yml" tool-subagent-list-agents "@deepseek-ai/dsh-tool-subagent-control/list-agents" \
            || fail "lanes has a disabled or renamed tool-subagent-list-agents"
    fi
    pass "lane control tools are present"

    awk '
        /^- id: subagent-director$/ { in_director = 1; next }
        in_director && /^- / { exit }
        in_director && /^  name: dsh-plugin-subagent-director$/ { named = 1 }
        in_director && /^  disabled:/ && $0 !~ /: false$/ { disabled = 1 }
        in_director && /^[[:space:]]+verifier:$/ { verifier = 1 }
        END { exit (named && verifier && !disabled) ? 0 : 1 }
    ' "$tmp/dump.yml" \
        || fail "subagent-director is missing, renamed, disabled, or has no verifier role"
    pass "verifier role is present"

    awk '
        /^- id: subagent-director$/ { in_director = 1; next }
        in_director && /^- / { exit }
        in_director && /^    maxDepth: 1$/ { capped = 1 }
        END { exit capped ? 0 : 1 }
    ' "$tmp/dump.yml" \
        || fail "subagent-director does not cap lane depth (maxDepth: 1 is required)"
    pass "lanes cannot delegate"
}

session_root() {
    local encoded
    encoded=$(printf '%s' "$workspace" | sed 's|^/||; s|/|-|g')
    printf '%s\n' "$dsh_home/sessions/--$encoded--"
}

is_subagent_session() {
    local verdict
    verdict=$(zstd -dc -- "$1" 2>/dev/null | python3 -c '
import json, sys
line = sys.stdin.readline()
try:
    event = json.loads(line)
except ValueError:
    raise SystemExit
print("yes" if event.get("origin") == "subagent" or (event.get("delegationDepth") or 0) > 0 else "no")
' 2>/dev/null | tr -d '\n')
    [ "$verdict" = "yes" ]
}

caller_session() {
    local dir
    [ -n "${DSH_SESSION_ID:-}" ] || return 0
    dir=$(session_root)/$DSH_SESSION_ID
    [ -f "$dir/session.v4.jsonl.zstd" ] || return 0
    is_subagent_session "$dir/session.v4.jsonl.zstd" && return 0
    printf '%s\n' "$dir"
    return 0
}

newest_session() {
    local dir log
    dir=$(session_root)
    [ -d "$dir" ] || return 0
    while IFS= read -r log; do
        [ -f "$log" ] || continue
        if is_subagent_session "$log"; then
            continue
        fi
        printf '%s\n' "${log%/*}"
        return 0
    done < <(find "$dir" -mindepth 1 -maxdepth 2 -name 'session.v4.jsonl.zstd' \
        -printf '%T@ %p\n' 2>/dev/null | sort -nr | cut -d' ' -f2-)
    return 0
}

check_session() {
    local dir=$session_dir
    if [ -z "$dir" ]; then
        dir=$(caller_session)
        [ -n "$dir" ] || dir=$(newest_session)
    fi
    [ -n "$dir" ] || fail "no session log found; open a session and re-run with --post"
    [ -f "$dir/session.v4.jsonl.zstd" ] || fail "no session log in $dir"

    local patch=$dsh_home/profiles/web/cordis.patch.yml
    [ -f "$patch" ] || fail "live patch not found: $patch; run ./install.sh"
    local since
    since=$(stat -c %Y -- "$patch" 2>/dev/null || printf '0')

    if ! zstd -dc -- "$dir/session.v4.jsonl.zstd" | python3 -c '
import json, sys

since = int(sys.argv[1]) * 1000 if len(sys.argv) > 1 else 0

header_preset = None
selected_preset = None
tools = None
request_time = None
subagent = False

for line in sys.stdin:
    try:
        event = json.loads(line)
    except ValueError:
        continue
    kind = event.get("type")
    if kind == "session":
        header_preset = event.get("agentPreset")
        subagent = event.get("origin") == "subagent" or (event.get("delegationDepth") or 0) > 0
    elif kind == "agent-preset/selected":
        selected_preset = (event.get("data") or {}).get("agentPreset")
    elif kind == "request/header" and tools is None:
        # The first request is the one the deploy seeded; a later request would
        # let a session created before the deploy pass.
        header = (event.get("data") or {}).get("header") or {}
        tools = [tool["name"] for tool in header.get("tools") or []]
        request_time = event.get("time")

if subagent:
    print("session is a subagent lane; run --post from a user session", file=sys.stderr)
    sys.exit(1)
preset = selected_preset if selected_preset is not None else header_preset
origin = "selection" if selected_preset is not None else "header"
if preset != "lanes":
    print(f"session preset is {preset!r} (from its {origin}), expected \"lanes\"", file=sys.stderr)
    sys.exit(1)
if tools is None:
    print("session has no request header yet; send it a message and re-run", file=sys.stderr)
    sys.exit(1)
if (request_time or 0) < since:
    print("session started before the live patch was written; start a new session after deploying and re-run", file=sys.stderr)
    sys.exit(1)

required = {"subagent_role", "send_message", "close_subagent", "interrupt_agent", "list_agents"}
forbidden = {"subagent", "subagent_fork", "workflow"}
missing = sorted(required - set(tools))
present = sorted(forbidden & set(tools))
if missing:
    print(f"missing lane tools: {missing}", file=sys.stderr)
    sys.exit(1)
if present:
    print(f"built-in delegation tools are mounted: {present}", file=sys.stderr)
    sys.exit(1)
print(f"session preset lanes ({origin}); tools {len(tools)}")
' "$since"; then
        fail "session $dir is not a valid lanes session"
    fi
    pass "session $(basename "$dir") is on lanes"
}

case "$mode" in
    pre) check_profile ;;
    post) check_session ;;
esac
