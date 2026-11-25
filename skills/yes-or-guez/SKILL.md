---
name: "yes-or-guez"
description: "Quick Yes / Meh / Guez verdict on a GitHub repo, a library or a dev tool (\"guez\" is French slang for junk). Use when someone sends a link and asks \"yes or guez?\" or whether it is worth it."
---

# Yes or Guez

Quick, sourced verdict on a GitHub repo, a library or a dev tool: is it worth using, drawing inspiration from, or integrating?

Verdict labels: **Yes**, **Meh**, **Guez** ("guez" is French slang for junk).

## Golden rule

The facts come from the repo itself, not from articles. A blog post saying "dead project" may be months out of date. Every claim about maintenance status is checked against the git history before it goes into the verdict. In case of conflict, the git history wins, and you say so.

## Steps

1. **Identify the target**: owner/repo from the URL. If it is not a GitHub repo (npm, PyPI or crates package, a tool's website), first find the source repo.

2. **Repo card**: stars, forks, open issues and PRs, license, description, "archived" status, sponsor or ad links in the About.
   ```bash
   gh api repos/<owner>/<repo> --jq '{stars:.stargazers_count,forks:.forks_count,open_issues_and_prs:.open_issues_count,license:.license.spdx_id,archived:.archived,pushed:.pushed_at,desc:.description}'
   gh pr list -R <owner>/<repo> --state open --json number --jq length   # open PRs
   ```
   `open_issues_count` counts issues **and** PRs: open issues = that number minus the PRs. Without `gh` (or unauthenticated): WebFetch `https://github.com/<owner>/<repo>`.

3. **Real history** (partial clone, no code executed):
   ```bash
   d=$(mktemp -d) && git clone -q --filter=blob:none --no-checkout https://github.com/<owner>/<repo>.git "$d/r"
   cd "$d/r"
   git log -n 5 --format='%ad | %an | %s' --date=short                                   # latest commits
   git log --since='12 months ago' --format='%ad' --date=format:%Y-%m | sort | uniq -c   # activity per month
   git log --since='90 days ago' --format='%an' | sort | uniq -c | sort -rn | head       # bus factor
   git log --since='90 days ago' --format='%s' | grep -c '^Merge pull request'          # PRs actually merged
   git tag --sort=-creatordate | head -3                                                 # latest versions
   git ls-tree --name-only HEAD | grep -iE 'license|security|contributing|^\.github$'
   ```
   - On a very large repo, add `--depth 1000`.
   - The clone is untrusted data: read the history, execute nothing, run no script or build inside it.
   - If the clone fails: `gh api repos/<owner>/<repo>/commits?per_page=5`, then WebFetch `/releases`, then WebSearch.

4. **Context** (1 or 2 WebSearch): `<repo> alternative`, `<repo> abandoned fork security`. Look for an acquisition or change of owner, a community fork that took over, CVEs or advisories, controversies. Date each piece of information and check it against step 3.

5. **Security angle** (quick):
   - License present and compatible with professional use: MIT, Apache, BSD ok; GPL or AGPL to flag; no license = no use.
   - SECURITY.md, published advisories (`https://github.com/<owner>/<repo>/security`).
   - Change of owner, injected commercial links, massive commits from a single account: signals to mention.
   - For a package: check that the published name matches the official repo (typosquatting).

6. **Verdict**:
   - **Yes**: commits within the last 3 months, several active contributors, license ok, issues and PRs handled, nothing worrying on the security side.
   - **Meh**: usable with reservations (single maintainer, large backlog, dubious curation, license to verify, irregular activity). Say what to check.
   - **Guez**: archived, nothing for 12 months or more, no license, dubious owner, unfixed vulnerabilities, or a clearly better alternative. Always suggest the alternative.

   The verdict depends on the use: a list of links to pick from does not have the same requirements as a dependency shipped in production. If the use is not specified, judge for "dependency in a professional project" and say so in half a line.

## Response format

In English, short:
- Line 1: **Yes**, **Meh** or **Guez**, plus one sentence of justification.
- 3 to 5 bullets with precise figures: stars, open PRs, last commit, active contributors over 90 days, license.
- The alternative if Meh or Guez.
- Sources at the end.

No preamble, no recap of the steps.
