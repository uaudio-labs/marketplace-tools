# Marketplace tools

The code behind the LUNA Add On Marketplace, shared by its two registries:

| Repository | Environment |
|---|---|
| [`uaudio-labs/marketplace`](https://github.com/uaudio-labs/marketplace) | production |
| [`uaudio-labs/marketplace-stage`](https://github.com/uaudio-labs/marketplace-stage) | stage |

Each registry holds only its data and settings: `add_ons/`, the generated `manifest.json`,
`marketplace.config.json`, its issue forms, and short workflows that call the reusable
workflows here. The scripts, their rules and their tests live here, so both environments
run the same code.

## Layout

- `.github/workflows/` — reusable workflows (`on: workflow_call`), one per registry
  workflow: `submit-add-on.yml`, `submit-take-down.yml`, `build-manifest.yml` and
  `audit-latest-releases.yml`. Each takes a `tools-ref` input and checks out the calling
  registry at the workspace root and this repo, at `tools-ref`, in `.marketplace-tools/`.
  `ci.yml` runs this repo's tests, and checks both registries' `add_ons/` against the scripts.
- `scripts/` — the checks and the steps the workflows run.
- `scripts/rules/` — the content checks' word lists and rules.
- `tests/` — `python3 -I -m unittest discover -s tests` (no network).

## A registry's files

`marketplace.config.json` names the environment's UA Universe Marketplace GitHub App, whose
issues need no contact e-mail or Rights box:

```json
{
    "universe_app_id": 5839818,
    "universe_bot_id": 358915749
}
```

| | `universe_app_id` | `universe_bot_id` |
|---|---|---|
| production | `5545873` | `350430415` |
| stage | `5839818` | `358915749` |

`check_add_on.py --event` refuses to run without it, and the **Build manifest** pull request
check validates it.

Each registry's workflows are the same in both repos. For example,
`.github/workflows/submit-add-on.yml`:

```yaml
name: Submit Add On

on:
  issues:
    types: [opened, edited, reopened]

permissions:
  contents: write
  pull-requests: read
  issues: write

jobs:
  submit:
    uses: uaudio-labs/marketplace-tools/.github/workflows/submit-add-on.yml@v1.0.0
    with:
      tools-ref: ${{ vars.MARKETPLACE_TOOLS_REF || 'v1.0.0' }}
    secrets: inherit
```

The triggers stay in the registry because GitHub only starts workflows from a repo's own
`.github/`. The caller's `permissions` are the most the reusable workflow's jobs get.
`secrets: inherit` passes the registry's `PUBLISHER_APP_ID` and `PUBLISHER_APP_KEY` (the
org's GitHub App, ua-marketplace-publisher) to the jobs that need them.

The required status check on a registry's `main` is named after both jobs: `manifest / check`.

## Releasing a new version

Both registries pin a release tag of this repo, and stage takes each one first.

1. Merge the change here and tag it: `git tag v1.1.0 && git push origin v1.1.0`.
2. In `marketplace-stage`, change every `@v1.0.0` and `'v1.0.0'` in `.github/workflows/` to
   `v1.1.0` in a pull request. Merge it and test.
3. Open the same pull request in `marketplace`.

Never move or delete a tag a registry pins.

## Testing a branch on stage

`uses: …@ref` must be written out, and issue workflows always run from a registry's `main`,
so a branch can't be tried by pushing one to stage. The scripts can instead:

1. Push the branch here.
2. In `marketplace-stage`, set the Actions variable `MARKETPLACE_TOOLS_REF` to the branch
   (Settings → Secrets and variables → Actions → Variables).
3. Open or edit a submission or takedown issue on stage, or run **Build manifest** or
   **Audit latest releases** from its Actions tab. They run the branch's `scripts/`.
4. Delete the variable. Production never sets it.

That covers everything in `scripts/` (the publish job's steps are `scripts/open_pull_request.sh`
for this reason). A change to a reusable workflow's YAML (its steps, permissions or inputs)
runs only from the `@ref` in the caller: to test one, point stage's callers at the branch on
stage's `main`, then put them back.

## Maintaining the marketplace

- Each listed repository is one file in the registry, `add_ons/<owner>.<repo>.json` (lower case), holding
  `{ "github": "https://github.com/<owner>/<repo>", "tag": "<release tag>", "files": [{ "name": "<file>.lunaaddon", "sha256": "<hex>" }] }`, plus
  `"private": true` for a repository only developers signed in to the GitHub CLI can read. A submitted entry also holds
  `"contact": "<e-mail>"`, the address from the submission issue, so maintainers know whom to
  ask about the Add On; it is left out of `manifest.json`. `"tag"` is required: it is the tag
  of the release `scripts/check_add_on.py` checked, and it is copied into `manifest.json`.
  `"files"` is required too: every `.lunaaddon` of that release with the lower-case hex SHA-256
  of what the check downloaded (which must match GitHub's own digest of the asset, where GitHub
  gives one), also copied into `manifest.json`. One
  file per entry means submission pull requests never conflict.
- `manifest.json` is generated: the **Build manifest** workflow rebuilds it from `add_ons/` on
  every push to the registry's `main` (`scripts/build_manifest.py`). Don't edit it by hand.
- The **Submit Add On** workflow handles issues labelled `add-on-submission` (the issue form adds
  it): it runs `scripts/check_add_on.py`, then `scripts/push_submission.sh` creates
  `submit/<owner>-<repo>` from `main` with the entry (for a repository already listed, the
  entry with the new tag, keeping `"private"` and, unless the issue gives a new one, `"contact"`), in a commit whose message closes the issue
  once it reaches `main`, and comments a link that opens the pull request, already filled in.
  `scripts/open_pull_request.sh` then opens the pull request as the org's GitHub App,
  ua-marketplace-publisher (the `uaudio-labs` organization does not let GitHub Actions'
  own token create pull requests), and merges it once the Universe package scan's commit
  status `universe/package-scan` (from ua-universe-marketplace) is `success` on its exact
  commit and every other check has passed. Editing the issue checks it again and updates the
  same branch (and its pull request, once open).
- A submission the scan wants a person for ("Needs a look"), whose scan doesn't finish, or
  whose checks fail stays open, and the issue says why. To accept it, review the Add On and
  the scan's findings, and merge. To decline, close the issue with a comment and delete its
  `submit/` branch.
- A submission the content checks flagged opens as a draft labelled `needs-review`, and the
  issue's comment lists what was found (profanity is masked). To approve it, review the Add
  On, mark the pull request ready for review and merge it. To decline, close the pull request
  and the issue. While an open or declined pull request from the branch has the label,
  editing the issue updates the pull request but keeps it held, so a declined repository is
  always reviewed by hand; one you merged is not held again.
- The content checks' word lists are `scripts/rules/blocked_words.txt` (profanity and slurs)
  and `scripts/rules/trademarks.txt` (other companies' names), and
  `scripts/rules/third_party_terms.txt` holds the third-party terms rules (a reason, a regex, the
  terms' link and the date they were last checked, per line; give each new rule an example in
  `tests/test_content_checks.py`), `scripts/rules/hardware.txt` the makers of hardware, by USB
  vendor and SysEx manufacturer id, and `scripts/rules/network_hosts.txt` the reviewed `network`
  servers (`ok` passes, `hold` and unlisted are reviewed). Companies change their terms: re-read
  each linked page at least every six months, update the reason if it changed, and bump its
  date (the issue's comment shows each date). Change them in a pull request here, which runs
  `tests/`, then release a new version.
- The **Audit latest releases** workflow runs every Monday (or by hand from the registry's
  Actions tab): `scripts/audit_latest.py` checks every listed repository again. First its listed
  release: it must still exist with every listed file matching its recorded SHA-256, and pass the
  third-party terms, hardware and network checks added since it was listed (findings a
  maintainer approved when listing it aren't repeated). Then its latest release, since LUNA lists
  the latest release whether or not anyone reviewed it: one that wouldn't pass, and one that
  passes but was never reviewed, are both reported. It changes nothing; it keeps one issue
  labelled `latest-release-audit` up to date, broken listings first, and closes it when there's
  nothing left. Follow up on each one: ask the builder to resubmit, or take it down.
- To remove an Add On, delete its file from `add_ons/`, or use a takedown request.
- The **Submit Take Down** workflow handles issues labelled `add-on-takedown` (opened with the
  registry's takedown form): it runs `scripts/check_takedown.py`, which checks the repository
  is listed, then `scripts/push_takedown.sh` creates `takedown/<owner>-<repo>` from `main`
  deleting the entry, in a commit that closes the issue once it reaches `main`, and comments a
  link that opens the pull request. The comment notes when the repository's owner opened the
  request. To decline, close the issue with a comment and delete its `takedown/` branch.

## Running the checks locally

```bash
python3 scripts/check_add_on.py https://github.com/<owner>/<repo>
python3 scripts/check_takedown.py https://github.com/<owner>/<repo> --registry ../marketplace/add_ons
python3 scripts/build_manifest.py --check ../marketplace/add_ons --config ../marketplace/marketplace.config.json
```
