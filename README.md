# office-runners-pick

The job that decides, at the start of a workflow run, whether its jobs go to
MeticulousHome's self-hosted office runners or to GitHub's. It lives apart from
the runners' own (private) repository so that public repositories can call it.

It reads the organization's runners once and says, for every slot type, whether
its jobs should take the office now: `true` when the organization switch
`OFFICE_RUNNERS` is `on`, the run is not a fork's pull request, and enough of
that type's runners are online and idle. Each job keeps its own fallback:

```yaml
jobs:
  pick:
    uses: MeticulousHome/office-runners-pick/.github/workflows/pick-runner.yml@main
    secrets:
      OFFICE_RUNNERS_READER_KEY: ${{ secrets.OFFICE_RUNNERS_READER_KEY }}
    # with:
    #   slots: 2   # idle runners a type needs; 0 means true whenever one is online
  build:
    needs: pick
    runs-on: ${{ fromJSON(needs.pick.outputs.general == 'true' && '["self-hosted","Linux","x64","office"]' || '"ubuntu-24.04"') }}
```

| Output | Labels (`types/`) |
| --- | --- |
| `general` | `self-hosted`, `Linux`, `X64`, `office` |
| `image` | `self-hosted`, `Linux`, `X64`, `office-image` |
| `jammy` | `self-hosted`, `Linux`, `X64`, `ubuntu-22.04` |

The labels in `types/` must match the ones the runners register.

`pick` runs on GitHub's runner for a few seconds and never fails: without its
App, or when the API does not answer, every type is `false`, with a warning,
and the jobs take their fallback. Its answer is a snapshot, so runs that start
together can all see the same idle slot and then wait for it.

## Setup (an organization owner)

An App, `office-runners-reader`, with only the organization permission
"Self-hosted runners: read", installed on the organization. Its id goes in the
organization variable `OFFICE_RUNNERS_READER_APP_ID` and a private key in the
organization secret `OFFICE_RUNNERS_READER_KEY`, both shared with the
repositories that call `pick`.

## Tests

```bash
test/pick.sh
```

It runs `pick-runner/pick.sh` against a fake `gh`; it needs bash and jq.
