# 01 — Architecture

> The whole system in one page. Everything else in `docs/` expands one part of this.

## Four constraints that shaped everything

Ordinary CI practice assumes you can build an immutable artifact, test it, and promote the exact same bytes forward. Salesforce breaks that assumption in four specific ways, and every design decision downstream is a response to one of them.

### 1. There is no `plan` before `apply`

`sf project deploy start` reports what it did. Nothing in the platform tells you what a deployment *would* change before you run it. Reviewers approve a diff of source files, which is a different question from "what will this do to production" — especially when someone has been editing metadata directly in the org.

**Response:** build the missing step. → [07](07-preflight-diff-and-validate.md)

### 2. The environment is the artifact

You cannot build a container and promote it through tiers. Each environment is a long-lived, mutable org that drifts: admins change things, managed packages update themselves, users create record types. "Deploy the same thing to staging and production" is an aspiration, not a mechanism.

**Response:** make the PR gate a *fresh* org, so at least one environment in the pipeline is known-clean and reproducible from source. → [04](04-pr-validation-ephemeral-orgs.md)

### 3. Configuration is metadata

Endpoints, credentials, trusted sites, and site definitions are deployable components, not runtime configuration. There is no `.env` file. "Same code, different config" therefore requires an explicit mechanism, or you get four divergent copies of your codebase.

**Response:** a per-environment directory overlay with an enforceable contract. → [06](06-environment-config-overlays.md)

### 4. Tests run in the target org

Test execution time is deployment time, on the target org's shared compute. A full run against production can exceed the time it took to write the change, and it is not parallelizable by throwing runners at it.

**Response:** a different test level at every tier, each chosen deliberately and each with a stated cost. → [05](05-deployment-and-test-strategy.md)

---

## The system

```mermaid
flowchart LR
    subgraph SRC ["Repository"]
        CORE["core/<br/><i>shared base</i>"]
        PA["product-a/"]
        PB["product-b/"]
        BASE["org-baseline/<br/><i>scratch only</i>"]
        OVL["dev-tools/metadata/&lt;env&gt;/<br/><i>config overlay</i>"]
    end

    subgraph CI ["GitHub Actions"]
        GATE["PR gate<br/>ephemeral org"]
        PRE["Preflight<br/>diff + validate"]
        REL["Reusable<br/>deploy"]
    end

    subgraph SH ["dev-tools/ (bash)"]
        ENV["environments/&lt;env&gt;.env"]
        SCRIPTS["deploy · validate<br/>report-diff · ephemeral-org-test"]
    end

    subgraph ORGS ["Salesforce orgs"]
        SCR[("scratch<br/><i>disposable</i>")]
        QAO[("qa")]
        UATO[("uat")]
        PRODO[("production")]
    end

    CORE --> GATE
    PA --> GATE
    PB --> GATE
    BASE --> GATE
    OVL --> REL

    GATE --> SCRIPTS
    PRE --> SCRIPTS
    REL --> SCRIPTS
    ENV --> SCRIPTS

    SCRIPTS --> SCR
    SCRIPTS --> QAO
    SCRIPTS --> UATO
    SCRIPTS --> PRODO

    PRE -.->|"reads live state"| PRODO
```

Three layers, with a hard boundary between them:

| Layer | Knows about | Does not know about |
| --- | --- | --- |
| **Workflows** (`.github/workflows/`) | Triggers, secrets, approval gates, artifacts | Salesforce |
| **Scripts** (`dev-tools/`) | `sf`, orgs, metadata, tests | GitHub |
| **Config** (`dev-tools/environments/`) | Which org, which directories, which test level | Both |

The boundary is what makes the pipeline debuggable. Every CI step is a script you can run on a laptop:

```bash
./dev-tools/deploy qa product-a     # precisely what the QA release workflow runs
./dev-tools/report-diff prod        # precisely what the preflight diff runs
```

There is no CI-only code path, so there is no class of bug that only reproduces in a runner.

---

## Flow of a change

```mermaid
sequenceDiagram
    participant Dev as Developer
    participant PR as PR to development
    participant Gate as Ephemeral org
    participant Tiers as qa- / uat- branches
    participant Pre as Preflight (PR to prod-*)
    participant Prod as Production

    Dev->>PR: open pull request
    PR->>Gate: create scratch org
    Gate->>Gate: packages, deploy all, seed, RunLocalTests
    Gate-->>PR: pass (org destroyed) / fail (org kept alive)
    PR->>Tiers: merge → deploy, no tests, fast feedback
    Tiers->>Pre: PR into prod-*
    Pre->>Prod: retrieve metadata → inverted diff artifact
    Pre->>Prod: check-only validate with full test run
    Pre-->>Dev: two checks + "what will change" artifact
    Dev->>Prod: merge (GitHub Environment approval) → deploy
    Note over Prod: Flows deploy inactive — someone must activate them
```

**Merging is the deploy.** No deploy button, no `workflow_dispatch`, no release script a human runs. Every environment has a branch; a push to that branch deploys to that org. → [03](03-branching-and-environments.md)

---

## What gates what

| Stage | Gate | Blocks on |
| --- | --- | --- |
| PR → `development` | Ephemeral org build + full test suite | Any failing test, in either product |
| PR → `prod-*` | Preflight diff | Nothing automatically — a human reads the artifact |
| PR → `prod-*` | Preflight validate | A check-only deployment that would fail |
| Merge → `prod-*` | GitHub Environment reviewers | A named human clicking approve |

Note the asymmetry: the diff blocks nothing. It is deliberately advisory, because "the org differs from the branch" is normal and frequent. Its job is to make an unreviewed change **visible**, not to stop the pipeline. The PR template makes reading it a checklist item, which is a social control rather than a technical one — and that is the honest description of it. → [15](15-lessons-learned.md)

---

## Deliberate non-goals

| Not doing | Why |
| --- | --- |
| Second-generation packaging (2GP) | This is org-based deployment with source tracking. 2GP is a different architecture, not a setting. |
| Quick-deploy from a validation | The validation runs on the PR head; the deploy runs on the merge commit. They are different trees. → [05](05-deployment-and-test-strategy.md) |
| Automated rollback | Salesforce deployments are atomic per request but not reversible. "Rollback" means deploying the previous commit forward, with its own test run. → [14](14-operational-runbook.md) |
| Delta deployments | Deploying only changed components is faster and much harder to reason about. Full-directory deploys are slow and boring; the pipeline optimizes elsewhere. |
| A paid DevOps platform | Not an objection to them. This is what the same outcome costs in YAML and bash, so you can price the difference. |

---

## Read next

- [02 — Repository layout](02-repository-layout.md) — why five package directories
- [03 — Branching & environments](03-branching-and-environments.md) — the branch matrix
- [09 — GitHub repository bootstrap](09-github-repository-bootstrap.md) — wiring it up by hand
- [15 — Lessons learned](15-lessons-learned.md) — what is wrong with all of this
