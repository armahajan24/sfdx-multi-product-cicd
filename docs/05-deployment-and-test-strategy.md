# 05 — Deployment and test strategy

## One deploy script

```bash
./dev-tools/deploy <environment> <product>
./dev-tools/deploy prod product-a
```

Everything environment-specific is in `dev-tools/environments/<env>.env`. Everything product-specific is a variable inside those files. There is no second deploy path.

That property is what makes the pipeline trustworthy: **the code path that deploys to production is the code path exercised on every QA deploy.** A separate production script is a script that is only tested in production.

## Target resolution

`buildDeployTargets()` assembles the `--source-dir` list in a fixed order:

1. `SHARED_DIRS` — `core`, plus scratch-only packages when the environment is scratch
2. `PRODUCT_<X>_DIRS` — resolved by name from the product argument
3. `OVERLAY_SHARED_SUBDIRS` under `OVERLAY_DIR` — the environment config
4. The product's Experience Cloud site directory and `.site-meta.xml`, if present

Both `deploy` and `validate` call it. A validation that resolved a different set than the deploy would produce confidence without evidence — which is worse than no validation, because people would act on it.

### Why subdirectories are enumerated rather than deploying the overlay wholesale

Because `experiences/` contains **both** products' sites. Deploying `dev-tools/metadata/prod/` as one directory would push product B's site definition during a product A release.

Enumerating costs a config line per metadata type and produces a real warning when one is missing in one environment — which is exactly the failure the overlay contract exists to prevent. → [06](06-environment-config-overlays.md)

---

## Deploy flags, and why each one is there

```bash
sf project deploy start \
  --target-org prod \
  --source-dir core --source-dir product-a ... \
  --test-level RunSpecifiedTests --tests X --tests Y ... \
  --wait 180 \
  --ignore-conflicts \
  --ignore-warnings
```

| Flag | Why |
| --- | --- |
| `--wait 180` | Long enough for a full production test run. Too short and the CLI returns while the deployment continues server-side, and the job reports a failure that is not one. |
| `--ignore-conflicts` | The org is the source of truth for nothing. If someone edited metadata directly, this deploy is *meant* to overwrite it. |
| `--ignore-warnings` | Salesforce warns on benign conditions. Suppressed so real failures stand out. |

**`--ignore-conflicts` deserves scrutiny.** It disables the platform's only protection against silently overwriting someone's direct org change. It is defensible *here* only because the preflight diff showed a reviewer exactly what would be overwritten before the merge. Without the preflight diff, do not use this flag — you have removed a safety net and replaced it with nothing. → [07](07-preflight-diff-and-validate.md)

---

## Test level per tier

| Tier | Level | What it buys | What it costs |
| --- | --- | --- | --- |
| Scratch (PR gate) | Deploy `NoTestRun`, then `RunLocalTests` | Separates metadata failures from code failures; results survive as an artifact | Two operations instead of one |
| QA | `NoTestRun` | Minutes, not an hour. QA exists for fast feedback. | A bad merge conflict resolution between the PR gate and this deploy is not caught here |
| UAT | `NoTestRun` | Same | Same — caught by preflight validate before production |
| Production | `RunSpecifiedTests`, explicit list | Deterministic and debuggable | Slow; the list is derived from source, so org-only tests never run |

The QA/UAT choice is the contentious one. The argument for it: the PR gate already ran the full suite against a production-shaped org, and a 40-minute QA deploy destroys the loop QA exists to provide. The argument against: branches diverge, and `NoTestRun` means nothing revalidates the merged result until preflight. Both are true. The mitigation is that preflight validate runs before production and catches it there.

---

## Why `RunSpecifiedTests` instead of `RunLocalTests`

`RunLocalTests` means "every test not in a managed package", which sounds exactly right and is simpler to configure.

The problem: **"local" includes unlocked packages and any test class present in the org but not in your repository.** A test you did not write, cannot see, and cannot fix will block your release at the worst possible moment.

`RunSpecifiedTests` with an explicit list is deterministic. The list is discovered at build time by grepping every `.cls` in the repository for `@isTest` (case-insensitively — the casing is inconsistent in real codebases), and written to `dev-tools/temp/test-classes.txt` so a failed run can be reconstructed.

```bash
grep -rl --include='*.cls' -i -E '@istest' .
```

**What this costs, plainly:**

- A test class that exists **only in the org** never runs. If someone created a test class in the production org directly, your deploy does not execute it, and its coverage still counts toward the 75% floor.
- The list is only as good as the grep. A class with the annotation in a comment is included harmlessly; a class using an unusual annotation form would be missed. Both are rare; only the second is dangerous.
- The command line gets very long. That is a cosmetic problem, not a functional one.

`discoverTestClasses()` refuses to proceed on an empty list, because an empty `RunSpecifiedTests` deploys with no verification and reports success.

---

## Validate-then-deploy

```mermaid
flowchart LR
    PR["PR into prod-*"] --> V["deploy validate<br/>real deploy, real tests,<br/>rolled back"]
    PR --> D["report-diff<br/>what will change"]
    V --> M{"merge"}
    D --> M
    M --> DEP["deploy start<br/>fresh run on the merge commit"]
```

The validation is **not** promoted to a quick deploy, and that is a deliberate correctness choice, not an oversight.

Salesforce lets you validate, get a deployment id, and later "quick deploy" it — skipping the test run entirely. It is a large time saving and this pipeline declines it, because **the validation runs on the PR head and the merge runs on the merge commit**. Different trees. Quick-deploying one as the other means shipping something no test run ever saw. On a fast-moving `development` branch that is not a theoretical risk.

The cost is that production tests run twice: once on the PR, once on the merge. For a suite that takes 40 minutes, that is 40 minutes of duplicated compute per release, and it is the largest single inefficiency in this pipeline. A defensible alternative is to require the PR branch to be up to date with the base (`strict: true` in branch protection) so the trees *are* identical, and then quick-deploy. That trades merge-queue friction for release time. Either choice is fine; picking one by accident is not.

---

## Post-deployment

### Publishing the Experience Cloud site

A site that is not republished keeps serving the previous build. The deployment reports success, and users see no change — a genuinely confusing failure mode, because nothing is broken and nothing is different.

`publishSite()` publishes and then **polls `BackgroundOperation` until the job completes**, because `sf community publish` returns as soon as the work is queued. The poll is bounded (`SITE_PUBLISH_TIMEOUT_SECONDS`, default 600). The version this was distilled from polled forever, which turned a stuck publish into a job that burned its entire timeout with no diagnostic.

### The Flow reminder

Salesforce deploys Flows **inactive**. There is no CLI flag to change that. Someone has to open Setup and click Activate.

The pipeline cannot fix this, so it does the next best thing: `POST_DEPLOY_REMINDER` in `prod.env` puts it in the success notification and the job summary. A manual step that is announced every single time is a manual step that gets done.

---

## Rollback

There is none, and there cannot be a good one.

Salesforce deployments are **atomic per request** — a failed deploy changes nothing — but they are not **reversible**. Once committed, there is no undo. Destructive changes (deleted fields, deleted objects) take data with them.

"Rollback" therefore means: revert the commit, push, and let the pipeline deploy the previous state forward, with its own full test run. That is slower than a rollback and it is the honest answer. Procedure in [14](14-operational-runbook.md).

The implication for release practice: **the preflight diff is your rollback plan.** Reading it before merging is cheaper than any recovery afterwards.
