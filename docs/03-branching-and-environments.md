# 03 — Branching and environments

## The matrix

| Branch | Org | Workflow | Test level | Gate |
| --- | --- | --- | --- | --- |
| `feature/*` | — | — | — | — |
| `development` | ephemeral scratch | `pr-validate-ephemeral-org.yml` | `RunLocalTests` | Full org build + all tests |
| `qa-product-a` / `qa-product-b` | `qa` | `release-qa.yml` | `NoTestRun` | Branch protection |
| `uat-product-a` / `uat-product-b` | `uat` | `release-uat.yml` | `NoTestRun` | Preflight diff on PR |
| `prod-product-a` / `prod-product-b` | `prod` | `release-prod.yml` | `RunSpecifiedTests` | Diff + validate on PR, reviewers on merge |
| `qa-apps` / `uat-apps` / `prod-apps` | analytics host | `release-apps.yml` | vitest in CI | Environment reviewers |

Ten Salesforce branches: two products × (development shared) + four tiers. Promotion is a merge from the tier below.

```mermaid
gitGraph
    commit id: "development"
    branch feature/change
    commit id: "work"
    checkout development
    merge feature/change tag: "PR gate: ephemeral org"
    branch qa-product-a
    commit id: "deploy → qa" type: HIGHLIGHT
    branch uat-product-a
    commit id: "deploy → uat" type: HIGHLIGHT
    branch prod-product-a
    commit id: "deploy → prod" type: HIGHLIGHT
```

---

## Merging is the deploy

There is no deploy button. No `workflow_dispatch`. No release script a human runs. A push to `prod-product-a` deploys product A to production, and that is the only way it happens.

**What this buys:**

- **One audit trail.** Every production change is a merge commit with an author, a reviewer, a timestamp, and a diff. There is no second log to reconcile.
- **No "who deployed what".** Git already answers it.
- **Nothing to forget.** You cannot merge and then fail to deploy, which is the most common release incident in button-driven pipelines.
- **Approval lives in one place** — branch protection plus GitHub Environments — and cannot be changed by a pull request, only by a repository admin. Encode the gate in workflow YAML and a PR can weaken it.

**What it costs, honestly:**

- **You cannot redeploy without a commit.** Re-running the workflow re-runs the same job; re-deploying after fixing something in the org by hand means an empty commit. Some teams add a `workflow_dispatch` trigger for exactly this. This pipeline does not, on the grounds that a deploy with no commit behind it is the thing that makes history untrustworthy — but it is a defensible choice either way.
- **Ten branches is a lot of branches.** They must be kept in sync, and a hotfix applied to `prod-product-a` has to be back-merged to `development` or it is lost on the next release. Nothing here automates that; it is a discipline. It is also the single most common source of "the fix disappeared" in this model.
- **Cherry-picking becomes routine**, and cherry-picking is how you get a production branch containing a change that never passed the gate.

---

## Why a branch per product, not one branch per tier

Because the two products release on different schedules. A single `prod` branch means product A cannot ship until product B is ready, or product B ships by accident.

The cost is that `core` changes propagate twice — merge into `qa-product-a` and `qa-product-b` separately — and can be at different tiers in each product at the same time. `core` at UAT for product A and at QA for product B is a legitimate state, and it is the state in which cross-product bugs hide.

Mitigation: the PR gate deploys **both** products into one org and runs everything. That is the only place the combination is tested, which is why it must not be narrowed to a per-product gate for speed.

---

## Test level per tier

| Tier | Level | Reasoning |
| --- | --- | --- |
| Scratch | Deploy `NoTestRun`, then `RunLocalTests` | Split so you know whether the metadata or the code failed |
| QA | `NoTestRun` | Correctness was gated on the PR; QA optimizes for turnaround |
| UAT | `NoTestRun` | Same |
| Production | `RunSpecifiedTests`, full explicit list | Deterministic, and immune to managed-package test failures |

Full reasoning and the costs of each: [05](05-deployment-and-test-strategy.md).

---

## Environment configuration is one file

```
dev-tools/environments/
  scratch.env    qa.env    uat.env    prod.env
```

Each declares the org alias, the test level, which directories ship, the overlay path, the site name, and whether to publish and seed. That is the entire environment matrix, and **adding a tier means adding a file** — not adding a script.

The system this was distilled from had eight deploy scripts, one per (environment × product). They diverged within months. One had a missing `-d` flag that silently skipped a metadata folder in production for an unknown length of time, and nobody found it by reading the code — the files were 95% identical, so nobody read them. → [15](15-lessons-learned.md)

---

## Name the same thing the same way

Branch, environment file, GitHub Environment, org alias, and overlay directory should all use one word per tier:

```
uat-product-a  ·  uat.env  ·  uat-product-a  ·  uat  ·  dev-tools/metadata/uat/
```

The original used one name for the UAT branch and a different one for its metadata directory. It cost somebody an afternoon roughly once a quarter, forever, and every single time the fix was "oh, right, that maps to the other folder". A rename is cheap early and never happens later.

---

## Concurrency

| Workflow | Group | Cancel in progress |
| --- | --- | --- |
| PR gate | `pr-gate-<pr-number>` | **Yes** — a new push obsoletes the running org build |
| Preflight diff / validate | `preflight-*-<pr-number>` | **Yes** |
| Releases | `release-<branch>` | **No** |

Releases must not cancel. Cancelling a running Salesforce deployment does not roll it back — the metadata API job continues server-side, and you have lost the ability to watch it. Two merges in quick succession queue; they do not race.
