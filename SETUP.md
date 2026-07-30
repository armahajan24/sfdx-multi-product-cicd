# Setup — from clone to first green pipeline

This is the shortest path that actually works. Budget about 30 minutes for steps 1–4, plus however long your org's managed packages take to install the first time.

Deeper explanation for each step lives in the linked docs. This page is the checklist.

---

## Prerequisites

| Tool | Why | Check |
| --- | --- | --- |
| Salesforce CLI (`sf` v2) | Everything | `sf --version` |
| Node.js 20+ | Lint, LWC Jest, front-end apps | `node --version` |
| `jq` | Every script parses `--json` output | `jq --version` |
| `git` + a bash shell | Scripts are bash (Git Bash on Windows is fine) | `bash --version` |
| `gh` CLI *(optional)* | Scripted GitHub bootstrap | `gh --version` |
| A Dev Hub org | Scratch org creation | `sf org list` |

> **Windows note:** these scripts are bash. Use Git Bash or WSL. If git strips the executable bit on checkout, run `chmod +x dev-tools/*` once.

---

## 1. Local project setup

```bash
git clone <your-fork> && cd sfdx-multi-product-cicd
npm install
cp dev-tools/lib/local-config.template.sh dev-tools/lib/local-config.sh
```

Open `dev-tools/lib/local-config.sh` and set at minimum:

```bash
DEV_HUB_ALIAS="devhub"          # your Dev Hub alias
SCRATCH_ORG_ALIAS="scratch"     # your working scratch org alias
```

`dev-tools/lib/local-config.sh` is git-ignored on purpose — it is per-developer, never shared.

Authenticate your Dev Hub:

```bash
sf org login web --alias devhub --set-default-dev-hub
```

---

## 2. Adapt the project to your org

Four files decide what this pipeline actually deploys. Edit them before your first run.

| File | Change |
| --- | --- |
| `sfdx-project.json` | Rename `core` / `product-a` / `product-b` to your real package directories; set `sourceApiVersion` to your org's API version |
| `config/project-scratch-def.json` | Set the edition, features, and settings your org actually needs — see [docs/12](docs/12-managed-packages-in-scratch-orgs.md), packages fail loudly when a feature is missing |
| `dev-tools/packages.conf` | List your managed packages, in dependency order, with real `04t` version ids — see [docs/12](docs/12-managed-packages-in-scratch-orgs.md) |
| `dev-tools/environments/*.env` | One file per tier: org alias, secret name, test level, which package dirs each product deploys — see [docs/03](docs/03-branching-and-environments.md) |

Everything else keys off those four.

---

## 3. Prove it locally before touching CI

Build a scratch org end to end. This exercises the same code path CI uses, so if it fails here it will fail there.

```bash
./dev-tools/rebuild-scratch-org product-a
```

That runs: create org → install managed packages → deploy `core` + `product-a` + `org-baseline` + the `scratch` overlay → assign permission sets → run setup Apex → import seed data → reset source tracking.

Then run the tests the PR gate will run:

```bash
./dev-tools/run-all-tests
```

If both are green, your project configuration is correct. If the org build fails, fix it here — debugging it inside a CI runner is strictly harder.

---

## 4. Wire up GitHub

Full detail in **[docs/09 — GitHub repository bootstrap](docs/09-github-repository-bootstrap.md)**. The short version:

**a. Create the branch matrix.**

```bash
for b in development qa-product-a qa-product-b uat-product-a uat-product-b prod-product-a prod-product-b; do
  git branch "$b" && git push -u origin "$b"
done
```

Set `development` as the repository default branch.

**b. Harvest an auth URL per org** — see [docs/10](docs/10-org-auth-and-secret-rotation.md). For each of your QA, UAT, and production orgs, signed in **as the CI service account**:

```bash
sf org login web --alias qa
./dev-tools/print-auth-url qa
```

**c. Store them as GitHub secrets.**

| Secret | Scope | Used by |
| --- | --- | --- |
| `SF_AUTH_URL_DEVHUB` | Repository | PR gate (scratch org creation) |
| `SF_AUTH_URL_QA` | Environment `qa-*` | QA deploys |
| `SF_AUTH_URL_UAT` | Environment `uat-*` | UAT deploys, UAT preflight diff |
| `SF_AUTH_URL_PROD` | Environment `prod-*` | Production deploys, preflight diff and validate |
| `NOTIFY_WEBHOOK_URL` | Repository | Pipeline notifications (optional) |

**d. Create the GitHub Environments** (`qa-product-a`, `qa-product-b`, `uat-…`, `prod-…`) and attach required reviewers to the production ones. **This is where deploy approval lives** — there is nothing in the workflow YAML that gates a production deploy.

**e. Turn on branch protection** for `development` and every `prod-*` branch, with the PR gate as a required status check.

Or do all of it at once:

```bash
./dev-tools/bootstrap-github --owner your-org --repo your-repo
```

The script is idempotent and prints every `gh` command before running it, so you can also read it as documentation and click through the UI instead.

---

## 5. First run

Open a trivial PR into `development`. You should see **`PR gate / ephemeral-org`** start, build a scratch org, run the tests, and delete the org — 20 to 45 minutes depending on your package set.

Then open a PR from `uat-product-a` into `prod-product-a`. You should get two checks and a downloadable **`prod-diff-<sha>`** artifact containing `diff-summary.txt` and `diff-full.txt`: the list of metadata your merge would change in production, and the change itself. Read it before you merge. That habit is the point of the whole pipeline.

---

## Troubleshooting the first run

| Symptom | Cause | Fix |
| --- | --- | --- |
| `Could not load dev-tools/lib/shared-functions.sh` | Running a script from the wrong directory | Run from the repo root: `./dev-tools/<script>` |
| `Permission denied` on a `dev-tools` script | Executable bit lost on a Windows checkout | `chmod +x dev-tools/*` and commit the mode change |
| Scratch org creation fails on a feature | Feature missing from the scratch definition, or not enabled on the Dev Hub | [docs/12](docs/12-managed-packages-in-scratch-orgs.md) |
| Deploy fails with unknown namespaced components | A managed package didn't install before the source deploy | [docs/12](docs/12-managed-packages-in-scratch-orgs.md) |
| `INVALID_GRANT` / expired authorization | The stored auth URL's refresh token is dead | [docs/10](docs/10-org-auth-and-secret-rotation.md) — rotate the secret |
| Preflight diff is enormous and mostly noise | Org-managed files being retrieved | Add them to `dev-tools/.diff-ignore` — [docs/07](docs/07-preflight-diff-and-validate.md) |
| Production deploy times out on tests | `RunSpecifiedTests` list has grown past the org's throughput | [docs/05](docs/05-deployment-and-test-strategy.md) |
