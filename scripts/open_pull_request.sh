#!/usr/bin/env bash
# Opens the pull request for a submission push_submission.sh pushed (submit-add-on.yml's
# publish job), as the org's GitHub App, ua-marketplace-publisher. It never merges: the
# Universe package scan reports on the pull request as a comment, not a check, so a
# maintainer reads it and merges by hand. A submission the content checks flagged opens as
# a draft labelled needs-review instead, and the branch stays held while an open or
# declined pull request from it has the label, even if a later edit of the issue comes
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
fi
