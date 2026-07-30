# 04 — PR validation with ephemeral orgs

Every pull request into `development` builds a complete, disposable, production-shaped Salesforce org from nothing, deploys every package into it, seeds it, runs the full test suite, and throws it away.

Implementation: [`dev-tools/ephemeral-org-test`](../dev-tools/ephemeral-org-test), triggered by [`pr-validate-ephemeral-org.yml`](../.github/workflows/pr-validate-ephemeral-org.yml).

## Why bother

The cheap alternative is a check-only deploy against a shared sandbox. It is faster and it is much weaker:

| | Shared sandbox validation | Ephemeral org |
| --- | --- | --- |
| Catches "won't deploy" | Yes | Yes |
| Catches "won't deploy **to a clean org**" | No | Yes |
| Affected by another team's in-flight changes | Yes | No |
| Two concurrent PRs interfere | Yes | No |
| Proves the repo can rebuild the product | No | Yes |
| Failed state inspectable | Sometimes | Always |
| Cost | Minutes | Tens of minutes |

That third-from-last row is the one that matters most over time. A codebase that cannot build itself from source into an empty org has an undocumented dependency on something a human once did by hand — and you find out during a disaster recovery, not during a release.

---

## The sequence

```mermaid
flowchart TD
    A["Create scratch org<br/>1-day lifetime"] --> B["Install managed packages<br/>via installedPackage metadata"]
    B --> C["Deploy ALL packages<br/>core + product-a + product-b<br/>+ org-baseline + coverage-support<br/>--test-level NoTestRun"]
    C --> D["Assign permission sets"]
    D --> E["Run setup Apex<br/>in filename order"]
    E --> F["Import seed data"]
    F --> G["sf apex run test<br/>--test-level RunLocalTests<br/>--code-coverage"]
    G -->|"pass"| H["Delete org<br/>notify success"]
    G -->|"fail"| I["KEEP org alive<br/>print login URL<br/>upload results<br/>fail the job"]

    style I fill:#7f1d1d,stroke:#dc2626,color:#fff
    style H fill:#14532d,stroke:#16a34a,color:#fff
```

---

## Five decisions inside that flow

### 1. Both products, one org

The gate deploys `product-a` **and** `product-b` together, which is not how production looks.

That is the point. `core` ships with both products; a change to it can break either. A product-scoped gate lets a `core` change pass while breaking the other product, and you find out at that product's next release — by which point the change is several merges deep.

This is the only place in the pipeline where the combination is tested. Resist narrowing it for speed.

### 2. Managed packages as metadata, not `sf package install`

The single biggest lever on whether this is viable at all.

`sf package install` runs one package per call. A realistic enterprise package set takes 20–40 minutes. Add that to every PR and nobody will tolerate the gate; they will ask for it to be made optional, and then it is not a gate.

Deploying `installedPackage` metadata installs the whole set in one deployment, typically in a couple of minutes. → [12](12-managed-packages-in-scratch-orgs.md)

### 3. Deploy without tests, then test separately

```bash
sf project deploy start ... --test-level NoTestRun
sf apex run test ... --test-level RunLocalTests
```

Combining them into one command is shorter and gives you one opaque failure. Split, the failure tells you immediately whether the *metadata* was invalid or the *code* was wrong — which are different people's problems and different fixes.

It also means test results exist as an artifact even when the deployment succeeded and only the tests failed.

### 4. On failure, keep the org

```bash
trap cleanupOnFailure ERR
```

The org is deleted on success and **deliberately kept** on failure, with a login URL printed into the log.

Debugging a Salesforce failure from CI output is guesswork: the error is often a component id and a message like "An unexpected error occurred". Logging into the org that failed and looking takes minutes. The org expires the next day on its own, so the leak is bounded.

This is the highest-value four lines in the whole pipeline, measured by developer time saved.

### 5. One-day org lifetime

Long enough to inspect a failure the next morning. Short enough that leaked orgs cannot exhaust the Dev Hub's active scratch org limit — which, when it happens, blocks every PR at once and looks like a broken pipeline rather than a quota problem.

---

## Runtime, and what to do about it

Typical: **20–45 minutes**, dominated by org creation and the test suite.

| Phase | Rough share |
| --- | --- |
| Scratch org creation | 3–8 min |
| Managed packages (as metadata) | 2–5 min |
| Metadata deploy | 5–15 min |
| Setup Apex + seed | 1–3 min |
| Apex tests | 10–25 min |

If it becomes intolerable, in order of value:

1. **Check the package install path first.** If someone switched to `--mode install`, that alone is 20+ minutes.
2. **Trim `org-baseline`.** It is a curated approximation; curation means deleting things.
3. **Trim seed data.** Every record is loaded on every run. → [11](11-scratch-org-data-seeding.md)
4. **Split the test run.** `sf apex run test --suite-names` across parallel jobs, at the cost of a more complex results merge.
5. **Do not** narrow it to one product. That trades a real guarantee for minutes.

---

## Failure modes and what they mean

| Symptom | Almost always |
| --- | --- |
| Org creation fails immediately | Dev Hub active-org limit reached — leaked orgs from failed runs. Check `sf org list --all`. |
| Org creation fails on a feature | `config/project-scratch-def.json` requests something the Dev Hub cannot grant |
| Package install fails | Dependency order in `dev-tools/packages.conf`, or a missing scratch-org feature → [12](12-managed-packages-in-scratch-orgs.md) |
| Deploy fails on unknown namespaced components | A package did not install before the source deploy |
| Deploy succeeds, setup Apex fails | Missing role, permission set, or a validation rule firing on setup records |
| Seed import fails | Object order, or a lookup to a record type/user that does not exist → [11](11-scratch-org-data-seeding.md) |
| Tests fail only in CI, never locally | The scratch definition or `org-baseline` has drifted from what developers build locally |
| Job times out at 90 minutes | Usually a package install that reverted to the slow path |

That last-but-one row is worth watching for. When CI and local builds diverge, the cause is nearly always that a developer's long-lived scratch org has accumulated state that a fresh org does not have. The fix is to rebuild locally — `./dev-tools/rebuild-scratch-org` — not to change CI.

---

## What this gate does not do

- **No LWC Jest.** `npm run test:unit` exists but is not wired into this workflow. It should be — it is fast, it needs no org, and it is a genuine gap. → [15](15-lessons-learned.md)
- **No static analysis.** No PMD, no Salesforce Code Analyzer. Also a gap.
- **No coverage threshold.** Coverage is collected and reported, not enforced. Salesforce enforces 75% at production deploy time, which means the pipeline finds out at the worst possible moment.
- **No fork support.** Secrets are unavailable to `pull_request` runs from forks, so the gate cannot authenticate. Fine for a private repo; a real limitation for anything open.
