#!/usr/bin/env bash
# Runs pick-runner/pick.sh, with the repository's types/, against a fake `gh`
# that answers with two pages of runners. It touches nothing outside a
# temporary directory:
#   test/pick.sh
set -euo pipefail
here=$(dirname "$(readlink -f "$0")"); t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
mkdir "$t/bin"
# Two pages, as `gh api --paginate` prints them. Labels as the slots register them.
cat > "$t/runners" <<'J'
{"total_count":6,"runners":[
 {"name":"office-desk-general-1-1","status":"online","busy":true,"labels":[{"name":"self-hosted"},{"name":"Linux"},{"name":"X64"},{"name":"office"}]},
 {"name":"office-desk-general-2-1","status":"online","busy":false,"labels":[{"name":"self-hosted"},{"name":"Linux"},{"name":"X64"},{"name":"office"}]},
 {"name":"office-desk-general-3-1","status":"offline","busy":false,"labels":[{"name":"self-hosted"},{"name":"Linux"},{"name":"X64"},{"name":"office"}]}]}
{"total_count":6,"runners":[
 {"name":"office-desk-image-1-1","status":"online","busy":true,"labels":[{"name":"self-hosted"},{"name":"Linux"},{"name":"X64"},{"name":"office-image"}]},
 {"name":"office-desk-jammy-1-1","status":"online","busy":false,"labels":[{"name":"self-hosted"},{"name":"Linux"},{"name":"X64"},{"name":"ubuntu-22.04"}]},
 {"name":"elsewhere","status":"online","busy":false,"labels":[{"name":"self-hosted"},{"name":"Linux"},{"name":"ARM64"}]}]}
J
cat > "$t/bin/gh" <<'S'
#!/usr/bin/env bash
echo "$*" > "$T/gh.args"
[ "${GH_FAILS:-}" = 1 ] && { echo "HTTP 403: Resource not accessible by integration"; exit 1; }
cat "$T/runners"
S
chmod +x "$t/bin/gh"
export T=$t PATH="$t/bin:$PATH" OWNER=MeticulousHome GH_TOKEN=token ENABLED=true
unset GITHUB_STEP_SUMMARY
fail() { echo "FAIL: $*"; cat "$t/out" 2>/dev/null; exit 1; }
pick() { : > "$t/out"; GITHUB_OUTPUT=$t/out "$here/../pick-runner/pick.sh" > "$t/log" 2>&1; }
got() { sed -n "s/^$1=//p" "$t/out"; }

SLOTS=1 pick || fail "slots 1"
[ "$(got general)" = true ] || fail "one idle general slot is enough"
[ "$(got general_online)" = 2 ] && [ "$(got general_idle)" = 1 ] || fail "counts: offline left out, x64 matches X64"
[ "$(got image)" = false ] && [ "$(got image_online)" = 1 ] && [ "$(got image_idle)" = 0 ] || fail "the image slot is busy"
[ "$(got jammy)" = true ] || fail "the idle jammy slot"
grep -q "orgs/MeticulousHome/actions/runners" "$t/gh.args" || fail "the organization's runners"
grep -q -- "--paginate" "$t/gh.args" || fail "every page"

SLOTS=2 pick || fail "slots 2"
[ "$(got general)" = false ] && [ "$(got jammy)" = false ] || fail "two needed, one idle"

SLOTS=0 pick || fail "slots 0"
[ "$(got general)" = true ] && [ "$(got image)" = true ] || fail "slots 0: true while online, busy or not"

# A host with only general slots: the other types have nothing online.
grep -v -e image -e jammy "$t/runners" > "$t/r" && mv "$t/r" "$t/runners"
SLOTS=0 pick || fail "no image slot"
[ "$(got image)" = false ] && [ "$(got image_online)" = 0 ] || fail "nothing online: false, even with slots 0"

rm -f "$t/gh.args"; ENABLED=false pick || fail "disabled"
[ "$(got general)" = false ] && [ "$(got image)" = false ] && [ "$(got jammy)" = false ] || fail "off: all false"
[ -e "$t/gh.args" ] && fail "asked the API while off"
GH_TOKEN='' pick || fail "no token"
[ "$(got general)" = false ] && grep -q "::warning::No token" "$t/log" || fail "no token: false, with a warning"
GH_FAILS=1 pick || fail "API error"
[ "$(got general)" = false ] && grep -q "::warning::Cannot read" "$t/log" || fail "API error: false, with a warning"

SLOTS=x pick && fail "slots that are not a number"
mkdir "$t/types"; printf 'IMAGE=x\n' > "$t/types/broken.conf"
TYPES=$t/types pick && fail "a type without labels"
echo "pick: all passed"
