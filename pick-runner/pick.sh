#!/usr/bin/env bash
# Says, for every slot type in types/, whether its jobs should go to the office
# now: `<type>=true` when enough of its runners are idle, `false` otherwise.
# Each job keeps its own fallback in its runs-on. Writes to $GITHUB_OUTPUT
# `<type>`, `<type>_online` and `<type>_idle` for every type.
#
# Environment:
#   SLOTS     how many idle runners of a type there must be; 0 says true
#             whenever one is online, and the job waits if they are busy
#   ENABLED   true when the office may be used at all (OFFICE_RUNNERS is on and
#             this is not a fork's pull request)
#   OWNER     the organization
#   GH_TOKEN  a token that can read the organization's self-hosted runners
#   TYPES     the directory of the types' .conf files (the repository's types/)
set -euo pipefail

out=${GITHUB_OUTPUT:-/dev/stdout}
summary=${GITHUB_STEP_SUMMARY:-/dev/null}
types_dir=${TYPES:-$(dirname "$(readlink -f "$0")")/../types}
slots=${SLOTS:-1}
[[ $slots =~ ^[0-9]+$ ]] || { echo "::error::slots must be a number: $slots"; exit 2; }

# The labels of each type, as its slots register them: {"general": [...], ...}
types='{}'
for f in "$types_dir"/*.conf; do
  labels=$(LABELS=''; # shellcheck source=/dev/null
           . "$f"; echo "$LABELS")
  [ -n "$labels" ] || { echo "::error::$f has no LABELS"; exit 2; }
  types=$(jq -c --arg t "$(basename "$f" .conf)" --arg l "$labels" '. + {($t): ($l | split(","))}' <<<"$types")
done
[ "$types" != '{}' ] || { echo "::error::no slot types in $types_dir"; exit 2; }

answer() { # <why>, and the counts as {"general": [online, idle], ...} on stdin
  local counts t online idle ok
  counts=$(cat)
  echo "$1"
  { echo "$1"; echo; echo "| Type | Online | Idle | Office |"; echo "| --- | --- | --- | --- |"; } >> "$summary"
  for t in $(jq -r 'keys[]' <<<"$types"); do
    online=$(jq -r --arg t "$t" '.[$t][0] // ""' <<<"$counts")
    idle=$(jq -r --arg t "$t" '.[$t][1] // ""' <<<"$counts")
    ok=false
    [ -n "$online" ] && [ "$online" -gt 0 ] && [ "$idle" -ge "$slots" ] && ok=true
    { echo "$t=$ok"; echo "${t}_online=$online"; echo "${t}_idle=$idle"; } >> "$out"
    echo "  $t: $ok (${online:-?} online, ${idle:-?} idle)"
    echo "| $t | ${online:--} | ${idle:--} | $ok |" >> "$summary"
  done
}

[ "${ENABLED:-false}" = true ] || { answer "The office runners are off for this run." <<<'{}'; exit 0; }
if [ -z "${GH_TOKEN:-}" ]; then
  echo "::warning::No token to read the office runners; every job takes its fallback."
  answer "No token to read the office runners." <<<'{}'; exit 0
fi

# Each page is {total_count, runners: [...]}; --paginate prints one per page.
if ! pages=$(gh api --paginate "orgs/${OWNER:?}/actions/runners?per_page=100" 2>&1); then
  echo "::warning::Cannot read the office runners ($pages); every job takes its fallback."
  answer "Cannot read the office runners." <<<'{}'; exit 0
fi

# A runner is of a type when it has all of the type's labels, without case, as
# GitHub matches them (the slots register X64, jobs ask for x64).
jq -s --argjson types "$types" '
  [.[].runners[] | select(.status == "online")
   | {busy, labels: [.labels[].name | ascii_downcase]}] as $runners
  | $types | with_entries(
      (.value | map(ascii_downcase)) as $want
      | [$runners[] | select(.labels as $have | all($want[]; . as $w | $have | index($w)))] as $mine
      | .value = [($mine | length), ($mine | map(select(.busy | not)) | length)])' <<<"$pages" |
  answer "Office runners online and idle, by type (idle needed: $slots)."
