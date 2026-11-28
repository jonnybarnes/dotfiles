#!/bin/bash
# Tests for claude/statusline.isaacaudet.sh — the Isaac Audet-inspired Claude
# Code status line (the variant symlinked from ~/.claude/statusline.sh).
#
# Sibling variants in claude/ (statusline.burnrate.sh, statusline.original.sh)
# are NOT covered by these tests.
#
# Width invariants.
#
# Expressed in USABLE width (what the renderer actually has: COLUMNS minus
# padding on both sides minus a margin), since that is what the script wraps on.
# Asserting invariants rather than fixed line counts keeps these from rotting
# every time a segment's content changes.
SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/statusline.isaacaudet.sh"
PAD=$(jq -r '.statusLine.padding // 0' "$HOME/.claude/settings.json" 2>/dev/null || echo 0)
OVERHEAD=$(( 2 * PAD + 1 ))
# Throwaway cache directory, so fixtures never reach the live status line's
# cache (~/.claude/statusline.sh is a symlink to the script under test).
export STATUSLINE_CACHE_DIR=$(mktemp -d)
CACHE="$STATUSLINE_CACHE_DIR/statusline-usage-cache.json"
REPO=$(mktemp -d)
cleanup() { rm -rf "$STATUSLINE_CACHE_DIR" "$REPO"; }
trap cleanup EXIT

cat > "$CACHE" <<'JSON'
{"five_hour":{"utilization":5.0,"resets_at":"2026-08-27T15:40:00+00:00"},
 "seven_day":{"utilization":7.0,"resets_at":"2026-08-28T02:00:00+00:00"},
 "extra_usage":{"is_enabled":false},
 "limits":[{"kind":"weekly_scoped","group":"weekly","percent":10,"resets_at":"2026-08-28T02:00:00+00:00","scope":{"model":{"display_name":"Fable"}},"is_active":true}]}
JSON
git -C "$REPO" init -q 2>/dev/null
git -C "$REPO" -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit -q --allow-empty -m init 2>/dev/null

widths() { python3 -c "
import sys,re,unicodedata
for ln in sys.stdin.read().rstrip('\n').split('\n'):
    p=re.sub(r'\033\[[0-9;]*m','',ln)
    print(sum(2 if unicodedata.east_asian_width(c) in 'WF' else 1 for c in p))"; }

pass=0; fail=0
check() { # usable, branch, model, cost
    local u="$1" branch="$2" model="$3" cost="$4"
    local w=$(( u + OVERHEAD ))
    git -C "$REPO" checkout -q -B "$branch" 2>/dev/null; rm -f "$STATUSLINE_CACHE_DIR"/git-*
    local stdin="{\"model\":{\"display_name\":\"$model\"},\"cwd\":\"$REPO\",\"cost\":{\"total_cost_usd\":$cost},\"context_window\":{\"context_window_size\":200000,\"current_usage\":{\"input_tokens\":45000,\"cache_read_input_tokens\":30000}}}"
    local out ws n mx=0 over=0
    out=$(TERM_WIDTH=$w bash "$SCRIPT" <<<"$stdin")
    ws=$(printf '%s' "$out" | widths)
    n=$(printf '%s\n' "$ws" | wc -l | tr -d ' ')
    while read -r c; do [ "$c" -gt "$u" ] && over=1; [ "$c" -gt "$mx" ] && mx=$c; done <<< "$ws"

    local why=""
    # INVARIANT 1: never exceed the usable width
    [ "$over" = "1" ] && why="line exceeds usable width"
    # INVARIANT 2: at most two lines, three in the narrow tier, where the
    # context figure has a line of its own rather than be clipped off line one
    local max_lines=2
    [ "$u" -lt 68 ] && max_lines=3
    [ "$n" -gt "$max_lines" ] && why="${why:-more than $max_lines lines}"
    # INVARIANT 3: the usage group always gets a line of its own, the last, so
    # that the reset times and the pace figure have room whatever line one
    # holds. The count is exact, so the layout cannot jump with the branch.
    # Bar-less rungs keep the group down to the 20-column minimum.
    if [ -z "$why" ]; then
        if [ "$n" != "$max_lines" ]; then why="$n lines, expected $max_lines"
        else
            case "$(printf '%s\n' "$out" | tail -n 1 | sed $'s/\033\[[0-9;]*m//g')" in
                5h*) ;; *) why="usage not on its own line" ;;
            esac
        fi
    fi

    local label="usable=$u branch=${#branch}ch model='${model:0:12}' lines=$n max=$mx"
    if [ -z "$why" ]; then echo "  PASS  $label"; pass=$((pass+1))
    else echo "  FAIL  $label -- $why"
         printf '%s\n' "$out" | sed $'s/\033\[[0-9;]*m//g' | sed 's/^/          /'; fail=$((fail+1)); fi
}

SHORT=main
LONG=feature/some-really-long-branch-name-here
M1="Opus 5"
M2="Opus 5 (1M context)"

echo "Sweep of usable widths, short branch:"
for u in 200 155 150 130 116 110 100 95 85 75 68 67 60 50 40 35 34 30 25 20; do check "$u" "$SHORT" "$M1" 0.50; done
echo "Sweep with the real long model name:"
for u in 200 150 116 100 85 68 40 30 20; do check "$u" "$SHORT" "$M2" 4.61; done
echo "Sweep with a long branch name:"
for u in 200 150 116 100 85 68 67 60 50 44 40 35 34 30 25 20; do check "$u" "$LONG" "$M2" 4.61; done
echo "Large cost figure:"
for u in 116 85 68; do check "$u" "$SHORT" "$M1" 1234.56; done
# ... and with a long branch, which is what makes the compact-tier branch budget
# bite: a four-digit cost is three columns wider than the budget assumed.
echo "Large cost figure with a long branch:"
for u in 68 69 70 75 85; do check "$u" "$LONG" "$M1" 1234.56; done

# Line one's head (model name, cwd) is chosen by measurement, not by tier: the
# full name and the directory are shown whenever they fit beside the branch.
line() { # line number, usable, branch, model -> that line with the colours stripped
    git -C "$REPO" checkout -q -B "$3" 2>/dev/null; rm -f "$STATUSLINE_CACHE_DIR"/git-*
    TERM_WIDTH=$(( $2 + OVERHEAD )) bash "$SCRIPT" <<<"{\"model\":{\"display_name\":\"$4\"},\"cwd\":\"$REPO\",\"cost\":{\"total_cost_usd\":0.5},\"context_window\":{\"context_window_size\":200000,\"current_usage\":{\"input_tokens\":45000,\"cache_read_input_tokens\":30000}}}" \
        | sed -n "$1p" | sed $'s/\033\[[0-9;]*m//g'
}
line1() { line 1 "$@"; }
expect() { # description, line, pattern it must match, [pattern it must not]
    local ok=1
    case "$2" in $3) ;; *) ok=0 ;; esac
    [ -n "${4:-}" ] && case "$2" in $4) ok=0 ;; esac
    if [ "$ok" = 1 ]; then echo "  PASS  $1"; pass=$((pass+1))
    else echo "  FAIL  $1"; echo "          $2"; fail=$((fail+1)); fi
}
DIR=${REPO##*/}
M3="Fable 5.2"

echo "Model name and cwd fill whatever room line one has:"
expect "usable=95: full model name and cwd when they fit" \
    "$(line1 95 "$SHORT" "$M3")" "Fable 5.2 │ $DIR │ *"
expect "usable=95, long branch: cwd gives way before the model name" \
    "$(line1 95 "$LONG" "$M3")" "Fable 5.2 │ ⎇ *" "*$DIR*"
expect "usable=68, long branch: model falls back to its family, not its version" \
    "$(line1 68 "$LONG" "$M3")" "Fable │ ⎇ *" "*$DIR*"
expect "usable=50: the narrow tier shows the cwd too, now it has the room" \
    "$(line1 50 "$SHORT" "$M3")" "Fable 5.2 │ $DIR │ ⎇ main ✔"
# The head is 9 + 3 + the cwd, and "│ ⎇ " plus the dirty mark take 7 more.
left=$(( 50 - 12 - ${#DIR} - 7 ))
expect "usable=50, long branch: the branch is cut to the room the head leaves" \
    "$(line1 50 "$LONG" "$M3")" "Fable 5.2 │ $DIR │ ⎇ ${LONG:0:$((left-1))}… ✔"
expect "usable=60, long branch: with room to spare the branch stops at its cap" \
    "$(line1 60 "$LONG" "$M3")" "Fable 5.2 │ $DIR │ ⎇ ${LONG:0:23}… ✔"

# The context figure sat at the end of line one, which is the end the renderer
# clips, so on a narrow pane with a long branch it was the first thing lost.
echo "Narrow tier: the context figure has a line of its own and is never cut:"
for u in 20 30 40 50 67; do
    expect "usable=$u, long branch: line two is the whole context figure" \
        "$(line 2 "$u" "$LONG" "$M2")" "█░░░ 75k/200k 37%"
done
expect "usable=20, long branch: line one keeps the model family and some branch" \
    "$(line1 20 "$LONG" "$M2")" "Opus │ ⎇ feature/… ✔"

# Below the narrowest rung with bars the usage group falls back to the bare
# numbers rather than disappearing, and gives up the per-model figure last.
echo "Narrow tier: the usage group survives as numbers once no bars fit:"
expect "usable=27: bars are still preferred whenever they fit" \
    "$(line 3 27 "$SHORT" "$M1")" "5h ░░░░░░ 5% │ 7d ░░░░░░ 7%"
expect "usable=24: no bars fit, so the numbers, per-model one included" \
    "$(line 3 24 "$SHORT" "$M1")" "5h 5% │ 7d 7% Fable 10%"
expect "usable=20: the 5h and 7d numbers alone" \
    "$(line 3 20 "$SHORT" "$M1")" "5h 5% │ 7d 7%"

echo; echo "pass=$pass fail=$fail"; [ "$fail" -eq 0 ]
