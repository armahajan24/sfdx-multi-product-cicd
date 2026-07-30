# 15 — Lessons learned

> The page that makes the rest of this credible. Every architecture document is a sales pitch unless it says what is wrong.

---

## What worked, and would be done again

### 1. The inverted preflight diff

Six lines of `awk` and a retrieve over the working tree, and it is the highest-value component in the pipeline by a wide margin. It repeatedly caught changes an admin had made directly in production that a deploy would have silently overwritten — a class of incident that is otherwise invisible until a user reports it.

It is a hack. Ship it anyway.

### 2. Ephemeral orgs as the PR gate

Expensive in wall-clock, and it buys a guarantee nothing else does: **the repository can rebuild the product from nothing.** Without it, undocumented manual org setup accumulates silently and you discover it during disaster recovery.

The corollary matters as much: **keep the failed org alive.** Four lines of `trap`, and it turned "read the log and guess" into "log in and look".

### 3. Bash scripts, not YAML logic

Every CI step is a script that runs on a laptop. There is no CI-only code path and therefore no class of bug that only reproduces in a runner. Every hour spent debugging by pushing commits to see what happens is an hour this design gives back.

### 4. One deploy script

The code path that deploys to production is exercised on every QA deploy. A separate production script is a script only tested in production.

### 5. Config overlays over build-time injection

Not because overlays are elegant — they are more directories and more ceremony — but because **config changes are reviewable and drift is visible in a diff**. The app pipeline's build-time injection ([08](08-frontend-app-pipeline.md)) produced more environment-specific incidents and each took longer to diagnose, because the evidence lived in a settings page rather than in git.

---

## What we would do differently

### 1. Consolidate the per-environment scripts on day one

The original grew as eight near-identical deploy scripts and twelve near-identical workflows, one per (environment × product). They diverged within months.

One had a missing `-d` flag that silently skipped a metadata folder in production. Nobody found it by reading the code, because the files were 95% identical and nobody reads the fifth copy of a file they have already read four times.

This repo ships the consolidated form. **Do it before the second copy exists, not after the eighth** — by then it is a refactor nobody has budget for.

### 2. Name the same thing the same way

The UAT branch and its metadata directory had different names. It cost someone an afternoon roughly once a quarter, forever, and every single time the fix was "oh, right, that maps to the other folder".

Branch, environment file, GitHub Environment, org alias, overlay directory: one word per tier. A rename is trivial at the start and never happens later.

### 3. Pin the CLI version

`npm install --global @salesforce/cli@latest` means a CLI release can break every workflow simultaneously, with no commit to blame and no obvious cause. Pin it; upgrade deliberately, in a PR you watch.

The same argument applies to third-party actions: `@v3` is a mutable tag. Pin to a SHA in any repo that holds production credentials.

### 4. Wire up the checks that are already written

`npm run lint` and `npm run test:unit` exist in `package.json` and **run in no Salesforce workflow.** LWC Jest tests are fast, need no org, and would catch real bugs before the 40-minute org build.

This is embarrassing rather than difficult. It is perhaps fifteen lines of YAML.

### 5. Add static analysis

No PMD, no Salesforce Code Analyzer, nothing. For a large Apex codebase that is a real gap — SOQL in loops, missing sharing declarations, and unbounded queries are exactly what static analysis is good at, and exactly what a human reviewer stops noticing after the fiftieth file.

---

## Known gaps, in priority order

These are precisely stated so someone can close them.

### 1. No overlay symmetry check

The single highest-value missing piece.

Nothing verifies that a file added to `dev-tools/metadata/qa/` also exists in `uat/` and `prod/`. The result is the canonical "worked in QA, broken in production" bug, and it is invisible in review because the reviewer is looking at the file that exists.

`buildDeployTargets()` warns on a missing *directory* at deploy time — too late, and the wrong granularity.

**Fix:** a CI job that compares file lists across all four environment directories and fails on any asymmetry. About twenty lines. → [06](06-environment-config-overlays.md)

### 2. No auth-expiry canary

Credential expiry is discovered by a failed release, always at the worst time.

**Fix:** a weekly scheduled workflow that authenticates to each org and fails loudly. About thirty lines. Converts a release-day emergency into a Tuesday ticket. → [10](10-org-auth-and-secret-rotation.md)

### 3. The preflight diff blocks nothing

It is advisory, and reading it is a PR-template checkbox — a social control that works exactly as well as the team's discipline on any given day.

**Fix:** fail the check when the diff touches files **outside the PR's own changed-file list**. That is a real "you are about to overwrite something you did not write" gate, and it does not fire on normal changes. → [07](07-preflight-diff-and-validate.md)

### 4. No coverage gate before production

Coverage is collected in the PR gate and not enforced. Salesforce enforces 75% at production deploy time, so the pipeline discovers the problem at the last possible moment.

**Fix:** fail the PR gate below a threshold — set slightly above 75% to leave headroom.

### 5. Production tests run twice

Once on preflight validate, once on the merge deploy. For a 40-minute suite that is 40 minutes of duplicated compute per release, and the largest single inefficiency here.

**Fix (pick one, consciously):** require the PR branch to be up to date with the base so the trees are identical, then quick-deploy the validated deployment id. Trades merge-queue friction for release time. → [05](05-deployment-and-test-strategy.md)

### 6. No app config-variable guard

A missing GitHub Environment variable renders as an empty string. `jq` writes it. The app deploys and fails in the browser.

**Fix:** a step asserting every required variable is non-empty before the build. Ten lines. → [08](08-frontend-app-pipeline.md)

### 7. Production credentials are repository-scoped

Because preflight needs production access on the PR, before approval. Anyone who can add a workflow to a branch can read production credentials.

**Fix:** a read-only service account for preflight, a deploy account for releases. Costs one org user. → [09](09-github-repository-bootstrap.md#step-5--secrets)

### 8. `packages.conf` and the metadata directory can diverge

Two representations of the same list, nothing enforcing agreement.

**Fix:** a check that parses both. Fifteen lines. → [12](12-managed-packages-in-scratch-orgs.md)

### 9. `org-baseline` drifts

Production changes; the scratch-org approximation does not. Slow, quiet erosion of how much the PR gate proves.

**Fix:** a scheduled job that retrieves the relevant metadata from production and opens a PR with the delta.

### 10. No DORA metrics

Deployment frequency, lead time, change failure rate, and MTTR are all derivable from data already in GitHub. None are collected, so "is this pipeline getting better or worse" is answered by vibes.

---

## Things that look like problems and are not

**Ten branches.** It looks heavy. It is the direct consequence of two products releasing independently, and the alternative — one branch per tier — means one product waits for the other. The branches are the cheaper problem.

**Full-directory deploys instead of delta deploys.** Delta deployment is faster and much harder to reason about: you must decide what "changed" means, handle deletions, and debug the cases where the delta was wrong. Full deploys are slow and boring, and the pipeline optimizes elsewhere.

**`--ignore-conflicts`.** Alarming in isolation, since it disables the platform's protection against overwriting direct org changes. Defensible *only* because the preflight diff shows a reviewer exactly what will be overwritten. Remove the diff and this flag becomes indefensible.

**Bash rather than a "real" language.** Every one of these scripts is orchestration: run a command, check a result, run the next. Bash is good at that, ships everywhere, and needs no runtime in the runner. The discipline that makes it survivable — arrays not string-eval, check the JSON not the exit code, no `exit` in the library — is in [`dev-tools/README.md`](../dev-tools/README.md).

---

## If you are starting from scratch

In order:

1. **Ephemeral-org PR gate.** The foundation. Everything else assumes the repo can build the product.
2. **One parameterized deploy script + one reusable workflow.** Before the second environment exists.
3. **The preflight diff.** Cheap, and it starts catching things immediately.
4. **Environment overlays** with a symmetry check from the beginning.
5. **Preflight validate** for production.
6. **Notifications**, sparingly.
7. Everything in the gaps list above.

Steps 1–3 get you most of the value. Steps 4–5 make it safe at scale. Step 6 is where teams usually start, and it is the least important thing on the list.
