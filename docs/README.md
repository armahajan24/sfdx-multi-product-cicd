# Documentation

The written architecture. Read [01](01-architecture.md) first; the rest expands one part of it.

## Understanding the design

| Doc | Covers |
| --- | --- |
| [01 — Architecture](01-architecture.md) | The whole system, and the four Salesforce constraints that shaped it |
| [02 — Repository layout](02-repository-layout.md) | Shared base, product overlays, scratch-only packages |
| [03 — Branching & environments](03-branching-and-environments.md) | The branch matrix, and why merge *is* the deploy |

## The mechanisms

| Doc | Covers |
| --- | --- |
| [04 — PR validation with ephemeral orgs](04-pr-validation-ephemeral-orgs.md) | A disposable production-shaped org per pull request |
| [05 — Deployment & test strategy](05-deployment-and-test-strategy.md) | Test levels per tier, dynamic test discovery, validate-then-deploy |
| [06 — Environment config overlays](06-environment-config-overlays.md) | Per-environment metadata, and the two ways this repo solves it |
| [07 — Preflight diff & validate](07-preflight-diff-and-validate.md) | Building a `plan` step for a platform that has none |
| [08 — Front-end app pipeline](08-frontend-app-pipeline.md) | SPA monorepo CI, selective fan-out, build-time config injection |

## Setting it up and running it

| Doc | Covers |
| --- | --- |
| [09 — GitHub repository bootstrap](09-github-repository-bootstrap.md) | Branches, Environments, protection rules, secrets vs variables |
| [10 — Org auth & secret rotation](10-org-auth-and-secret-rotation.md) | Auth URLs, the CI service account, the rotation runbook |
| [11 — Scratch org data seeding](11-scratch-org-data-seeding.md) | Extracting from a real org, sanitizing, loading, ordering |
| [12 — Managed packages in scratch orgs](12-managed-packages-in-scratch-orgs.md) | Both install strategies, and why timing decides your CI design |
| [13 — Observability & notifications](13-observability-and-notifications.md) | Pipeline signal, RUM, sourcemaps |
| [14 — Operational runbook](14-operational-runbook.md) | Add an environment, add a product, triage a failure, roll back |

## The honest part

| Doc | Covers |
| --- | --- |
| [15 — Lessons learned](15-lessons-learned.md) | What worked, what we would change, and ten precisely-stated gaps |

Also: [diagrams/](diagrams/) — standalone Mermaid sources for slides and wikis.
