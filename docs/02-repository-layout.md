# 02 — Repository layout

## Package directories

Declared in `sfdx-project.json`. **Order matters** — SFDX resolves conflicts by directory order, and `core` is the default.

| Directory | Ships to | Contains |
| --- | --- | --- |
| `core/` | Every product, every environment | Shared Apex, LWC, objects, the trigger framework |
| `product-a/` | Product A only | Product A metadata |
| `product-b/` | Product B only | Product B metadata |
| `org-baseline/` | **Scratch orgs only** | A curated approximation of production org configuration |
| `coverage-support/` | **Scratch orgs only** | Tests that exist to clear the 75% coverage floor |
| `dev-tools/metadata/` | Per environment | Config overlays — [06](06-environment-config-overlays.md) |

Plus `apps/`, which is not Salesforce metadata at all — [08](08-frontend-app-pipeline.md).

## The shape

```mermaid
flowchart TB
    subgraph always ["Deployed everywhere"]
        CORE["core/"]
    end
    subgraph exclusive ["Mutually exclusive"]
        PA["product-a/"]
        PB["product-b/"]
    end
    subgraph scratchonly ["Scratch orgs only"]
        BASE["org-baseline/"]
        COV["coverage-support/"]
    end
    subgraph perenv ["Selected per environment"]
        OVL["dev-tools/metadata/&lt;env&gt;/"]
    end

    CORE --> DEPLOY{{"deploy env product"}}
    PA -.->|"if product-a"| DEPLOY
    PB -.->|"if product-b"| DEPLOY
    BASE -.->|"if scratch"| DEPLOY
    COV -.->|"if scratch"| DEPLOY
    OVL --> DEPLOY
    DEPLOY --> ORG[("target org")]
```

---

## Isolation is enforced by the deploy layer, not the platform

This is the single most important thing to understand about the layout.

**SFDX will not stop you deploying both products to the same org.** There is no manifest, no dependency declaration, no build-time check. Package directories are directories.

The boundary is enforced in exactly one place — `buildDeployTargets()` in `dev-tools/lib/shared-functions.sh`, driven by the per-product variables in `dev-tools/environments/<env>.env`:

```bash
SHARED_DIRS="core"
PRODUCT_A_DIRS="product-a"
PRODUCT_B_DIRS="product-b"
```

Both `deploy` and `validate` call that one function. That is deliberate: a check-only validation that resolves a different directory set than the real deploy is worse than no validation, because it produces confidence without evidence.

The consequence: **if you bypass the deploy script, the boundary does not exist.** A developer running `sf project deploy start -d product-b --target-org prod` will happily install product B into product A's production org. The protection is procedural — nobody has direct deploy access to production — not technical.

---

## Why `org-baseline` exists

A scratch org is not your production org. It has none of the record types, page layouts, queues, roles, sharing rules, or picklist values that accumulated over years. Code that passes in a bare scratch org can still fail in production, and the reverse.

`org-baseline` is a curated approximation of that configuration, deployed only to scratch orgs. It is the difference between "the tests passed" and "the tests passed in an org that resembles the one we deploy to".

**The safeguard is naming, not tooling.** `org-baseline` appears in `dev-tools/environments/scratch.env` and in no other environment file. Nothing else prevents it reaching production. Add it to `qa.env` and you have removed the safeguard, and no error will tell you.

**It drifts.** Production changes; this does not. Two mitigations, both imperfect:

1. Refresh periodically by retrieving from production and committing the delta.
2. Watch the preflight diff. A recurring, unexpected diff on the same metadata usually means this package has fallen behind. → [07](07-preflight-diff-and-validate.md)

---

## Why `coverage-support` exists, and why it is separate

Salesforce enforces **75% org-wide Apex coverage** on production deployments. Org-wide, not per-change: a well-tested release can be blocked by untested code written years ago by someone who has left.

`coverage-support` holds tests written to clear that floor.

This is debt, not a pattern. A test whose purpose is a percentage verifies nothing, and it obscures exactly the code most likely to break. Keeping it in a separate, clearly-named, CI-only package is a deliberate choice: **it makes the debt countable.** "How much of our coverage is real?" becomes a directory listing. Scatter the same classes through `core/` and the answer becomes unknowable.

If the directory is growing, that is the finding.

---

## Apex layering inside a package

```
<package>/main/default/classes/
    controllers/   @AuraEnabled entry points for LWC and Aura
    services/      Business logic
    selectors/     SOQL, encapsulated
    other/         Trigger handlers, framework, utilities
    tests/         Everything @isTest
```

Conventional, and worth stating because the pipeline depends on one part of it: `discoverTestClasses()` finds test classes by grepping every `.cls` for `@isTest`, case-insensitively, not by directory. A test class outside `tests/` is still found. That is intentional — a discovery mechanism that depends on people filing things correctly will eventually miss a test in the production deploy, silently. → [05](05-deployment-and-test-strategy.md)

### Triggers

One trigger per object, registered on every event, delegating immediately:

```apex
trigger AccountTrigger on Account (before insert, before update, after insert, after update) {
    new AccountTriggerHandler().run();
}
```

The handler extends a base class that dispatches on `Trigger.operationType` and supports a bypass flag. Logic lives in the handler, never in the trigger body — a trigger body cannot be unit tested without DML, and cannot be bypassed during a data load. That second property matters more than it sounds: see the seeding failures in [11](11-scratch-org-data-seeding.md).

---

## Ignore files

### `.forceignore` — never round-trips to an org

| Pattern | Why |
| --- | --- |
| `package.xml` | Deployment is directory-based here; a stray manifest confuses source tracking |
| `**/*.ts`, `**/tsconfig.json`, `**/jsconfig.json` | TypeScript is tooling, not metadata |
| `**/__tests__/**` | Jest tests are not deployable |
| `**/.eslintrc.json` | Same |
| `**/profiles/Admin.profile-meta.xml` | Differs in every org, contains every permission, conflicts forever |
| `**/appMenus/AppSwitcher.appMenu-meta.xml` | Org-managed ordering; will fight you |

The last two are worth dwelling on. Both are *legitimate* metadata that you *can* deploy — and both change on their own in every org, so keeping them in source produces a permanent, meaningless diff that trains people to ignore diffs. Excluding them costs a small amount of fidelity and buys back the credibility of the preflight review.

### `.gitignore` — never committed

Standard Salesforce and Node entries, plus:

| Path | Why |
| --- | --- |
| `dev-tools/lib/local-config.sh` | Per-developer org aliases. The template is committed; the copy is not. |
| `dev-tools/temp/`, `temp/` | Scratch space for test results and generated lists |
| `diff-*.txt` | Preflight diff output; belongs in an artifact, not a commit |
| `.env`, `.env.*` | Never |

---

## Adding a third product

Should be four things, none of them code:

1. `product-c/` directory
2. `PRODUCT_C_DIRS="product-c"` and `PRODUCT_C_SITE="product-c-site"` in each `dev-tools/environments/*.env`
3. Branches `qa-product-c`, `uat-product-c`, `prod-product-c`
4. Two jobs per release workflow, and the matching GitHub Environments

`buildDeployTargets()` resolves `PRODUCT_C_DIRS` by name, so no script changes. If adding a product requires editing a script, the abstraction has leaked — file it as a bug. Full procedure: [14](14-operational-runbook.md).
