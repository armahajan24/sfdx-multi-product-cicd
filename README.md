# SFDX Multi-Product CI/CD Blueprint

An end-to-end, production-proven CI/CD architecture for a Salesforce DX monorepo that ships **two independent products out of one codebase**, across **four environments**, using nothing but **GitHub Actions, the `sf` CLI, and bash**.

No paid DevOps platform. No proprietary release tool. Roughly 1,500 lines of YAML and shell.

This repository is a **reference implementation and written architecture**, distilled and genericized from a system that has been running real deployments for a large multi-package Salesforce org. Names, orgs, products, and identifiers are placeholders — the mechanics are the real thing.

---

## The problem this solves

Salesforce deployment has four properties that make ordinary CI practice fail:

| Problem | Why it hurts |
| --- | --- |
| **No `plan` before `apply`** | `sf project deploy start` tells you what *it* did, not what *will* change. Reviewers approve a diff of source files, not a diff of the org. |
| **The environment is the artifact** | You cannot build a container and promote it. Every environment is a long-lived, mutable org that drifts. |
| **Config is metadata** | Endpoints, credentials, and site definitions live *in the deployable*, so "same code, different config" is not free the way a `.env` file is. |
| **Tests run in the target org** | Test time is deployment time. A full run against production can take longer than the change took to write. |

The architecture here answers each one explicitly, and the docs explain *why* each choice was made, including where it was the wrong one.

---

## Architecture at a glance

```mermaid
flowchart TB
    subgraph dev ["Feature work"]
        FB["feature/*"]
    end

    subgraph gate ["PR gate — ephemeral org"]
        SO["Create scratch org<br/>Pre-stage managed packages<br/>Deploy all packages<br/>Seed data + setup Apex<br/>RunLocalTests<br/>Destroy on green"]
    end

    subgraph pre ["Pre-production gate"]
        DIFF["Inverted org diff<br/>(the missing 'plan')"]
        VAL["Check-only validate<br/>RunSpecifiedTests"]
    end

    FB -->|"PR"| SO
    SO -->|"merge"| DEV["development"]
    DEV -->|"merge"| QA["qa-product-a / qa-product-b"]
    QA -->|"merge"| UAT["uat-product-a / uat-product-b"]
    UAT -->|"PR"| DIFF
    UAT -->|"PR"| VAL
    DIFF --> PROD["prod-product-a / prod-product-b"]
    VAL --> PROD

    QA -->|"push"| QAORG[("QA org")]
    UAT -->|"push"| UATORG[("UAT org")]
    PROD -->|"push"| PRODORG[("Production org")]
```

**Merging is the deploy.** There is no deploy button, no `workflow_dispatch`, no release script a human runs. Every environment has a branch; a push to that branch deploys to that org. Approval lives in GitHub branch protection and Environments, not in YAML.

---

## The five ideas worth stealing

### 1. Build the `plan` Salesforce doesn't give you
On every PR into a production branch, CI authenticates to the live org, **retrieves the org's metadata directly over the working tree**, and then runs `git diff`. Because the retrieve overwrote the branch with org state, git's raw diff reads *org → branch*. Six lines of `awk` invert the `+`/`-` prefixes to reorient it as **"what this deploy will change in production"**, and the result is uploaded as a PR artifact.

It is a hack. It is also the single most valuable thing in this pipeline. → [docs/07](docs/07-preflight-diff-and-validate.md)

### 2. Every PR gets a disposable production-shaped org
The PR gate creates a real scratch org, pre-stages managed packages as `installedPackage` **metadata** (turning a ~30-minute package install into a ~2-minute deploy), deploys every package directory, seeds data, runs the full local test suite, and deletes the org. On failure the org is deliberately **left alive** and a login URL is printed, so the failing state is inspectable rather than a log to squint at. → [docs/04](docs/04-pr-validation-ephemeral-orgs.md)

### 3. One base package, two product overlays
`core/` deploys with everything. `product-a/` and `product-b/` never deploy together. `org-baseline/` mimics production org config and deploys to scratch orgs only. Product isolation is enforced by explicit package-directory selection in the deploy layer, because SFDX itself will not enforce it for you. → [docs/02](docs/02-repository-layout.md)

### 4. Environment config as a directory overlay
Anything whose *value* differs per org — named credentials, trusted sites, custom metadata, Experience Cloud site config — lives in `dev-tools/metadata/<env>/` and never in a product package. Each deploy appends its environment's overlay. The contract is enforceable: a file in the overlay must exist in **every** environment folder and in **no** product package. → [docs/06](docs/06-environment-config-overlays.md)

### 5. A test-level strategy per tier, chosen deliberately
Scratch: deploy with `NoTestRun`, then run `RunLocalTests` separately. QA/UAT: `NoTestRun`, optimizing for iteration speed. Production: `RunSpecifiedTests` with an explicitly enumerated list, discovered at build time by scanning the source for `@isTest`. Each has a real cost, and [docs/05](docs/05-deployment-and-test-strategy.md) states all of them.

---

## Repository map

```
.github/
  actions/setup-sf/        Composite action: install sf CLI, authenticate from an auth URL
  workflows/               8 workflows — one gate, one reusable deploy, thin callers
dev-tools/
  lib/                     Shared bash library (logging, org lifecycle, notify, Apex, sites)
  environments/            One .env per tier — the whole environment matrix, declaratively
  metadata/<env>/          Environment config overlays
  one-time-deploy/         Managed packages as installedPackage metadata
  deploy | validate | report-diff | ephemeral-org-test | rebuild-scratch-org | ...
config/                    Scratch org definition
data/                      Sanitized seed data + plan
docs/                      The written architecture (start at 01)
core/ product-a/ product-b/ org-baseline/ coverage-support/
apps/                      Front-end SPA monorepo (embedded analytics host)
```

---

## Getting started

New to this repo? Read in this order:

1. **[SETUP.md](SETUP.md)** — the path from clone to first green pipeline.
2. **[docs/01-architecture.md](docs/01-architecture.md)** — the whole picture in one page.
3. **[docs/09-github-repository-bootstrap.md](docs/09-github-repository-bootstrap.md)** — the manual GitHub wiring nobody documents: branches, environments, protection rules, secrets.
4. **[docs/15-lessons-learned.md](docs/15-lessons-learned.md)** — what we'd do differently, stated plainly.

### Full documentation index

| Doc | Covers |
| --- | --- |
| [01 — Architecture](docs/01-architecture.md) | The whole system, and the four Salesforce-specific constraints that shaped it |
| [02 — Repository layout](docs/02-repository-layout.md) | Shared base, product overlays, scratch-only packages |
| [03 — Branching & environments](docs/03-branching-and-environments.md) | The branch matrix, and why merge *is* the deploy |
| [04 — PR validation with ephemeral orgs](docs/04-pr-validation-ephemeral-orgs.md) | The scratch-org gate, end to end |
| [05 — Deployment & test strategy](docs/05-deployment-and-test-strategy.md) | Test levels per tier, dynamic test discovery, validate-then-deploy |
| [06 — Environment config overlays](docs/06-environment-config-overlays.md) | The overlay contract, and the two ways this repo solves per-env config |
| [07 — Preflight diff & validate](docs/07-preflight-diff-and-validate.md) | Building a `plan` step for a platform that has none |
| [08 — Front-end app pipeline](docs/08-frontend-app-pipeline.md) | SPA monorepo CI, selective fan-out, build-time config injection |
| [09 — GitHub repository bootstrap](docs/09-github-repository-bootstrap.md) | Branches, Environments, protection rules, secrets vs variables |
| [10 — Org auth & secret rotation](docs/10-org-auth-and-secret-rotation.md) | Auth URLs, the CI service account, the rotation runbook |
| [11 — Scratch org data seeding](docs/11-scratch-org-data-seeding.md) | Pulling data out of a real org, sanitizing it, loading it back |
| [12 — Managed packages in scratch orgs](docs/12-managed-packages-in-scratch-orgs.md) | Both install strategies, ordering, and why timing decides your CI design |
| [13 — Observability & notifications](docs/13-observability-and-notifications.md) | Pipeline signal, RUM, sourcemaps |
| [14 — Operational runbook](docs/14-operational-runbook.md) | Adding an environment, adding a product, triaging a failed deploy |
| [15 — Lessons learned](docs/15-lessons-learned.md) | Honest tradeoffs and the improvement roadmap |

---

## What this is not

- **Not a drop-in product.** It assumes you will read the shell scripts and adapt them. The value is the architecture and the reasoning, not the copy-paste.
- **Not a package-development (2GP) pipeline.** This is org-based deployment with source tracking. Unlocked/managed package pipelines have a different shape.
- **Not opinion-free.** Several choices here are defensible rather than optimal, and [docs/15](docs/15-lessons-learned.md) says which.

## License

MIT — see [LICENSE](LICENSE). Use it, fork it, strip it for parts.
