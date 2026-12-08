#!/usr/bin/env bash
# Opens the pull request for a submission push_submission.sh pushed (submit-add-on.yml's
# publish job), as the org's GitHub App, ua-marketplace-publisher, and merges it only once
# the Universe package scan has passed the exact commit it merges (status
# universe/package-scan from ua-universe-marketplace: success) and every other check has
# passed. The App may bypass protect-main, which requires that status, so this script is
# what holds it to the scan. A scan that wants a person ("Needs a look") or that doesn't
# finish leaves the pull request for a maintainer. A submission the content checks flagged
# opens as a draft labelled needs-review instead, and the branch stays held while an open
# or declined pull request from it has the label, even if a later edit of the issue comes
# back clean.
#
# Needs: GH_TOKEN (the App's token), GH_REPO, ISSUE (the issue number), and BRANCH, TITLE,
# BODY and REVIEW from push_submission.sh.
set -euo pipefail

[[ "$BRANCH" =~ ^submit/[a-z0-9-]+-[a-z0-9._-]+$ ]] || { echo "unexpected branch '$BRANCH'" >&2; exit 1; }

# Held for a maintainer when this run's checks flagged it, when a pull request
# from the branch that is open or was declined (closed unmerged) carries the
# label, or when either answer is missing: fail closed, never merge by default.
# One a maintainer approved and merged doesn't hold later updates.
labelled="$(gh pr list --head "$BRANCH" --state all --label needs-review --json state \
    --jq 'any(.[]; .state != "MERGED")')"
hold=false
[[ "$REVIEW" != "false" || "$labelled" != "false" ]] && hold=true

pr="$(gh pr list --head "$BRANCH" --state open --json number --jq '.[0].number // empty')"
if [[ -z "$pr" ]]; then
    # A held one opens as a draft, which gh pr merge refuses, so it can't be
    # merged even if this run stops before labelling it.
    draft=()
    [[ "$hold" == "true" ]] && draft=(--draft)
    url="$(gh pr create --base main --head "$BRANCH" --title "$TITLE" --body "$BODY" "${draft[@]}")"
    pr="${url##*/}"
else
    gh api -X PATCH "repos/$GH_REPO/pulls/$pr" -f title="$TITLE" -f body="$BODY" >/dev/null
fi
echo "Pull request #$pr"

if [[ "$hold" == "true" ]]; then
    gh label create needs-review --force --color D93F0B \
        --description "Flagged by the content checks; a maintainer merges it by hand"
    gh api -X POST "repos/$GH_REPO/issues/$pr/labels" -f 'labels[]=needs-review' >/dev/null
    gh issue comment "$ISSUE" --body "#$pr is waiting for a maintainer's review before it is listed."
    exit 0
fi

sha="$(gh pr view "$pr" --json headRefOid --jq .headRefOid)"
held() {
    gh issue comment "$ISSUE" --body "#$pr is waiting for a maintainer's review before it is listed: $1"
    exit 0
}

# The scan's latest status on this commit, from the scanner itself. It is
# pending while it scans and stays pending ("Needs a look") when it wants a
# person, so anything but success after it has finished holds the pull request.
scan=""
for _ in $(seq 1 60); do
    scan="$(gh api "repos/$GH_REPO/commits/$sha/statuses?per_page=100" --jq \
        '[.[] | select(.context == "universe/package-scan" and .creator.login == "ua-universe-marketplace[bot]")][0] // {} | "\(.state // "")\t\(.description // "")"')"
    state="${scan%%$'\t'*}"
    [[ -n "$state" && ! ( "$state" == "pending" && "${scan#*$'\t'}" == Scanning* ) ]] && break
    sleep 15
done
echo "Package scan: $scan"
[[ "${scan%%$'\t'*}" == "success" ]] || held "the package scan didn't pass it (${scan#*$'\t'})."

if ! gh pr checks "$pr" --watch --interval 15; then
    held "the checks on it failed."
fi

# A maintainer may have held it, or pushed to it, while it waited.
if [[ "$(gh pr view "$pr" --json labels,isDraft --jq '.isDraft or any(.labels[]; .name == "needs-review")')" != "false" ]]; then
    echo "#$pr is held for review"
    exit 0
fi
gh pr merge "$pr" --merge --match-head-commit "$sha"
