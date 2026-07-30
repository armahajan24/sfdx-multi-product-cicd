# 09 — GitHub repository bootstrap

> The manual wiring nobody documents. Every step here is a click or a command someone has to perform once, and the pipeline does not work until they all exist.

Two ways through: the **manual UI path** below (what most people need, and what you should read even if you script it), or:

```bash
./dev-tools/bootstrap-github --owner your-org --repo your-repo --dry-run
```

That script is idempotent and prints every `gh` command before running it, so it doubles as an executable version of this page. It deliberately does **not** set secrets — see step 5.

---

## Step 1 — Repository and remote

```bash
git init
git add .
git commit -m "Initial commit: CI/CD pipeline"
git remote add origin git@github.com:your-org/your-repo.git
git push -u origin main
```

If your scripts lost the executable bit on a Windows checkout, fix it now — CI will fail with `Permission denied` otherwise:

```bash
git update-index --chmod=+x dev-tools/deploy dev-tools/validate dev-tools/report-diff dev-tools/ephemeral-org-test dev-tools/rebuild-scratch-org dev-tools/run-all-tests dev-tools/install-packages dev-tools/export-seed-data dev-tools/import-seed-data dev-tools/print-auth-url dev-tools/bootstrap-github
git commit -m "Mark dev-tools scripts executable"
```

---

## Step 2 — The branch matrix

```bash
for b in development \
         qa-product-a qa-product-b \
         uat-product-a uat-product-b \
         prod-product-a prod-product-b \
         qa-apps uat-apps prod-apps; do
  git branch "$b" && git push -u origin "$b"
done
```

Then set the default branch to `development` (Settings → General → Default branch). Everything targets `development`; leaving the default as `main` means every PR opens against the wrong base and someone eventually merges one.

**Create them all now, even the ones you will not use for months.** A branch created later starts from wherever `development` happens to be, which is rarely what you want for a production branch.

---

## Step 3 — GitHub Environments

Settings → Environments → New environment. Create:

```
qa-product-a    qa-product-b
uat-product-a   uat-product-b
prod-product-a  prod-product-b
qa-app-one      uat-app-one     prod-app-one
qa-app-two      uat-app-two     prod-app-two
```

An Environment does two jobs here:

1. **Scopes variables.** The app pipeline reads `vars.HOST_APP_ID` and friends from the Environment of the job, so each tier gets its own values with no code change.
2. **Holds the approval gate.** This is where production approval lives.

### Why the gate is here and not in YAML

There is no approval step in `release-prod.yml`. Deliberately.

A gate in workflow YAML can be weakened by a pull request. A gate on a GitHub Environment can only be changed by a repository admin, in a different part of the interface, with its own audit log. That difference matters precisely when it is being circumvented.

**On `prod-product-a`, `prod-product-b`, and every `prod-app-*`:**

- **Required reviewers** — the people allowed to release. Not everyone.
- **Wait timer** (optional) — a few minutes of "are you sure" before the job starts.
- **Deployment branches** — restrict to the matching `prod-*` branch, so nothing else can target this environment even if a workflow is edited to try.

The job pauses *before its first step*. Nobody authenticates to production until a human approves.

---

## Step 4 — Branch protection

Settings → Branches → Add rule.

### `development`

| Setting | Value |
| --- | --- |
| Require a pull request | Yes, 1 approval |
| Dismiss stale approvals | Yes |
| Require status checks | **`ephemeral-org`** |
| Require branches up to date | Yes |
| Allow force pushes / deletions | No |

### `prod-product-a`, `prod-product-b`

| Setting | Value |
| --- | --- |
| Require a pull request | Yes, 1+ approvals |
| Require status checks | **`diff-against-target-org`**, **`validate-against-production`** |
| Restrict who can push | The release group only |
| Allow force pushes / deletions | No |

### Getting the check names right

Status check names are the **job name**, not the workflow name. From this repo:

| Workflow | Job name → check name |
| --- | --- |
| `pr-validate-ephemeral-org.yml` | `ephemeral-org` |
| `preflight-diff.yml` | `diff-against-target-org` |
| `preflight-validate.yml` | `validate-against-production` |
| `apps-ci.yml` | `check (app-one)`, `check (app-two)` |

A misspelled required check is **silently permissive**: GitHub waits for a check that will never report, or — depending on configuration — treats it as absent and lets the merge through. Verify by opening a real PR and confirming the required check appears in the merge box with the exact name you typed.

Note the matrix checks: `check (app-one)` only runs when that app changed, so requiring it would block every PR that does not touch it. Leave app checks unrequired, or use a merge-queue-friendly aggregate job.

---

## Step 5 — Secrets

Settings → Secrets and variables → Actions → New repository secret.

| Secret | Scope | Used by |
| --- | --- | --- |
| `SF_AUTH_URL_DEVHUB` | Repository | PR gate — creates scratch orgs |
| `SF_AUTH_URL_QA` | Repository | QA deploys |
| `SF_AUTH_URL_UAT` | Repository | UAT deploys, UAT preflight diff |
| `SF_AUTH_URL_PROD` | Repository | Production deploys, preflight diff and validate |
| `NOTIFY_WEBHOOK_URL` | Repository | Pipeline notifications (optional) |
| `HOST_API_TOKEN` | Repository | App publishing |
| `RUM_CLIENT_TOKEN`, `RUM_API_KEY` | Repository | App observability (optional) |

Get the auth URLs with `./dev-tools/print-auth-url <alias>` — full procedure in [10](10-org-auth-and-secret-rotation.md).

### Why the production auth URL is a repository secret, not an environment secret

This looks wrong at first glance, so here is the reasoning.

Environment secrets are more tightly scoped, and scoping the production auth URL to the `prod-product-a` Environment would be better — except that **preflight diff and preflight validate need production access on the pull request, before any approval**. Putting the secret behind an approval gate means the preflight checks cannot run until someone approves, which inverts the entire point of preflight.

So: the secret is repository-scoped, and the **Environment provides the approval gate rather than secret isolation**. That is a real, deliberate weakening — anyone who can add a workflow to a branch can read production credentials in a job.

Mitigations, in order of effort:

1. Restrict who can push workflow changes (`.github/**` in a CODEOWNERS file, with required review).
2. Use a **read-only** service account for the preflight checks and a separate deploy account for releases. This is the right answer and costs one more org user.
3. Accept it, and rely on branch protection over `.github/`.

Pick one consciously.

**`bootstrap-github` does not set secrets on purpose.** An auth URL should be pasted by a human who can see which org it came from. A scripted secret upload is exactly how the QA credential ends up in the production slot.

---

## Step 6 — Variables

Settings → Secrets and variables → Actions → **Variables** tab, and per-Environment for the app pipeline.

| Variable | Scope | Example |
| --- | --- | --- |
| `HOST_URL` | Repository | Analytics host instance URL |
| `HOST_APP_ID` | Per app environment | Host-assigned app id |
| `HOST_PROXY_ID` | Per app environment | Host-assigned proxy id |
| `HOST_DATASET_ID` | Per app environment | Dataset backing this tier |
| `HOST_ASSET_DOMAIN` | Repository | Asset domain for sourcemap prefixes |
| `RUM_APP_ID` | Per app environment | RUM application id |
| `FEATURE_FLAG_CLIENT_KEY`, `FEATURE_FLAG_API_URL` | Per app environment | Public flag client config |

**Variables, not secrets**, because none of these are credentials, and secrets are unreadable after saving. A wrong dataset id in a secret is invisible; in a variable you can see it and fix it.

The trap: **a missing variable is an empty string, not an error.** `${{ vars.HOST_APP_ID }}` for a variable that does not exist renders as `""`, `jq` writes it, and the app deploys broken. Double-check each Environment's variable list against the table above. → [08](08-frontend-app-pipeline.md)

---

## Step 7 — Actions settings

Settings → Actions → General.

| Setting | Value | Why |
| --- | --- | --- |
| Actions permissions | Allow actions by this org + selected actions | This repo uses `actions/*` and `dorny/paths-filter`. An allowlist stops a compromised third-party action reaching your org credentials. |
| Workflow permissions | **Read repository contents** | Every workflow declares `permissions: contents: read`. Default write is unnecessary. |
| Allow PRs to approve workflow runs | Off | |
| Artifact retention | 30 days | Preflight diffs are the audit trail for what changed in production. |
| Fork PR secrets | Off (default) | The PR gate cannot run on fork PRs. Correct: it would hand Dev Hub credentials to anyone who can open a PR. |

Consider pinning third-party actions to a commit SHA rather than a tag. A tag is mutable; `@v3` can become different code tomorrow. This repo uses tags for readability, which is a convenience choice — for a repo holding production credentials, pin them.

---

## Step 8 — First runs

Verify in this order. Each step depends on the previous one working.

**1. PR gate.** Open a trivial PR into `development`.
Expect: `ephemeral-org` starts, creates a scratch org, runs tests, deletes the org. 20–45 min.
If it fails at authentication, `SF_AUTH_URL_DEVHUB` is wrong or expired → [10](10-org-auth-and-secret-rotation.md).

**2. QA deploy.** Merge into `qa-product-a`.
Expect: `Release · QA / deploy-qa-product-a` runs and deploys.
If the job never starts, the branch does not match the `on.push.branches` list, or the `paths` filter excluded everything you changed.

**3. Preflight.** Open a PR from `uat-product-a` into `prod-product-a`.
Expect: two checks, and a downloadable **`prod-diff-<sha>`** artifact.
Download it. Read `diff-summary.txt`. If it lists hundreds of files you did not touch, your org and repository have drifted — that is a finding, and it is exactly what this is for.

**4. Production deploy.** Merge that PR.
Expect: the job **pauses for approval**. If it does not, the required reviewer is not configured on the Environment — stop and fix that before anything else.

---

## Checklist

- [ ] All ten branches exist; default is `development`
- [ ] Every GitHub Environment created
- [ ] Required reviewers on all `prod-*` environments (**verified by watching a deploy pause**)
- [ ] Branch protection on `development` and both `prod-*` branches
- [ ] Required status check names match job names exactly
- [ ] All `SF_AUTH_URL_*` secrets set and verified by a successful run
- [ ] App variables set in every app Environment
- [ ] Workflow permissions read-only; artifact retention 30 days
- [ ] A conscious decision recorded about the production-secret scoping tradeoff in step 5
