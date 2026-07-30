# 07 — Preflight diff and validate

> Building the `plan` step Salesforce does not have.

This is the most valuable thing in the pipeline, and it is a hack.

## The gap

Terraform shows you a plan before it applies. Kubernetes has `--dry-run=server`. Salesforce has nothing equivalent: `sf project deploy start` tells you what it *did*.

So a Salesforce release review is a review of a **source diff** — what changed in the branch since the last merge. That answers a different question from the one that matters:

> *What will this deployment change in the production org?*

Those diverge whenever the org has changed outside the pipeline, which on any real Salesforce org is constantly: an admin edits a flow, someone adds a picklist value in Setup, a package upgrade rewrites a permission set. Every one of those is silently overwritten by the next deploy touching that component, and no source diff shows it.

---

## The mechanism

```mermaid
flowchart TD
    A["Checkout the PR branch"] --> B["Authenticate to the live target org"]
    B --> C["sf project retrieve start<br/><b>directly over the working tree</b>"]
    C --> D["Working tree now holds ORG state<br/>Git index still holds BRANCH state"]
    D --> E["Restore .diff-ignore paths<br/>(permanent, expected noise)"]
    E --> F["git diff<br/>reads: org → branch (backwards)"]
    F --> G["awk -f invert_diff.awk<br/>swap +/- prefixes"]
    G --> H["diff-full.txt<br/>reads: branch → org<br/><b>'what this deploy will change'</b>"]
    H --> I["Upload as PR artifact<br/>+ summary in the job page"]
```

The trick is step C. `sf project retrieve start` writes the org's version of each file into the checkout. Git now sees the org as the *new* state and the branch as the *old* one, so a raw `git diff` reads backwards — your additions appear as deletions.

Six lines of `awk` fix that:

```awk
/^---/    { print; next }
/^\+\+\+/ { print; next }
/^@@/     { print; next }
/^-/      { sub(/^-/, "+"); print; next }
/^\+/     { sub(/^\+/, "-"); print; next }
          { print }
```

Headers pass through; content-line prefixes swap. Output is still a valid unified diff.

**All three files are kept as artifacts:** `diff-summary.txt` (names only), `diff-full.txt` (inverted, the readable one), and `diff-full-inverted.txt` (raw). The raw one is there so anyone can verify the transformation rather than trust it — an inverted diff that inverted incorrectly would be worse than none.

---

## Why "retrieve over the working tree" and not something cleaner

It looks reckless. Cleaner-sounding alternatives, and why they were not used:

| Alternative | Problem |
| --- | --- |
| Retrieve into a temp directory, then `diff -r` | Loses git's rename detection, whitespace handling, and unified-diff format. You end up reimplementing `git diff` badly. |
| `sf project deploy preview` | Reports which components would deploy, not what would change inside them. Component names, not content. |
| Metadata API `describe` comparison | Enormous, and gives you a component inventory rather than a diff. |
| A commercial org-comparison tool | Works well. Costs money and adds a vendor to the release path. That is a legitimate trade, just a different one. |

Retrieving over the tree gets `git diff` — with all of git's diffing machinery — for free. It requires a clean checkout, which CI always has, and `report-diff` refuses to run locally on a dirty tree.

---

## Scoping: what gets retrieved

```bash
DIFF_TYPES="classes triggers flows lwc aura objects pages permissionsets flexipages layouts staticresources"
```

Retrieving *everything* is slow and floods the diff with metadata nobody reviews — installed-package components, org-managed settings, auto-generated layouts. Retrieving too little means a change deploys unreviewed.

This list is the compromise: metadata types where an unnoticed org-vs-branch divergence actually causes an incident. **Tune it for your org, and revisit it every time something surprises you in production.** A surprise is evidence that a type belongs on the list.

`org-baseline` and `coverage-support` are excluded entirely — they exist only in scratch orgs, so retrieving them would produce a diff claiming production is missing everything.

---

## `.diff-ignore`

Some files differ between org and branch on **every** run, structurally, forever. Experience Cloud `.site-meta.xml` is the usual offender: it carries org-specific URLs and guest-user references that can never match.

They are restored after retrieval, so they contribute nothing:

```bash
grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' dev-tools/.diff-ignore > pathspec.txt
git checkout --pathspec-from-file=pathspec.txt
```

`--pathspec-from-file` has no comment syntax — every line is a pathspec — hence the `grep`. The version this was distilled from passed the file directly and could not carry comments, so nobody knew why the entries were there.

**Adding an entry here is a change to your review process, not a formatting tweak.** The cost of a wrong entry is silent: a real change stops being reviewed and nobody notices, because the diff simply looks clean. The bar should be: it differs every time, for a structural reason, and reviewing it has never once caught a real problem.

---

## The diff blocks nothing

It is advisory by design. "The org differs from the branch" is normal and frequent; failing the PR on it would mean failing every PR.

Its job is to make an unreviewed change **visible**. The PR template turns that into a checklist item:

- [ ] I downloaded the preflight diff artifact and read `diff-summary.txt`
- [ ] Every file in that diff is one I intended to change

That is a social control, not a technical one, and it is worth being clear-eyed about: it works exactly as well as the team's discipline. A stronger version would fail the check when the diff touches files outside the PR's own changed-file list — a real "you are about to overwrite something you did not write" gate. That is a genuinely good idea and it is not implemented here. → [15](15-lessons-learned.md)

---

## Preflight validate

The diff's companion, running on the same PR.

```bash
sf project deploy validate --target-org prod ... --test-level RunSpecifiedTests --tests ...
```

A check-only deployment: a **real** deployment against the **real** org running the **real** tests, then discarded.

| | Preflight diff | Preflight validate |
| --- | --- | --- |
| Question | What will change? | Will it succeed? |
| Runs tests | No | Yes, all of them |
| Duration | ~5–15 min | As long as the real deploy |
| Blocks the PR | No | Yes |

`validate` shares `buildDeployTargets()` with `deploy`, so what is validated is exactly what will ship. And when an environment is configured for `NoTestRun`, `validate` **escalates** to `RunSpecifiedTests` — a validation that runs no tests proves nothing, and this is the one place the environment file does not get the last word.

The validation id is deliberately not reused as a quick deploy. Reasoning in [05](05-deployment-and-test-strategy.md).

---

## Reading a preflight diff

Roughly in order of how alarmed to be:

1. **Files you changed, changing as expected.** Fine. This is most of it.
2. **Files you did not touch, showing changes.** Someone edited the org directly, and this deploy will overwrite them. Find out whether that was deliberate before merging.
3. **Deletions you did not intend.** A component present in the org and absent from the branch. Usually means someone created it in the org; occasionally means someone deleted it from source without meaning to.
4. **Whitespace-only churn in a metadata file.** Usually the org reformatting on retrieve. Harmless, but if it is constant, consider `.diff-ignore`.
5. **An enormous diff on a component nobody touched.** Often a managed package upgraded itself in the org.

Case 2 is the one this whole mechanism exists for.
