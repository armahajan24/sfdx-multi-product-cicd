# 06 — Environment configuration overlays

## The problem

On most platforms, "same code, different config" is a `.env` file read at runtime.

On Salesforce, configuration **is metadata**. A named credential, a trusted site, a custom metadata record, an Experience Cloud site definition — all deployable components, all baked into the artifact. There is no runtime layer to vary.

So you must vary the artifact, and there are only three ways to do it:

1. **Branch per environment with divergent content.** Fastest to start. Guarantees that a change made in one environment's branch is missing from another, and merges become negotiations. Do not.
2. **Post-deploy mutation** — deploy one version, then patch the org with Apex or the API. Works, adds a second deployment mechanism to reason about, and the org's real state is now a function of two systems.
3. **A per-environment overlay in source.** More directories, one mechanism.

This pipeline takes option 3.

---

## The layout

```
dev-tools/metadata/
  scratch/  qa/  uat/  prod/
    cspTrustedSites/
    customMetadata/
    experiences/
      product-a-site/   product-a-site.site-meta.xml
      product-b-site/   product-b-site.site-meta.xml
    externalCredentials/
    namedCredentials/
    remoteSiteSettings/
```

`dev-tools/metadata` is registered as a package directory in `sfdx-project.json`, so this tree is source-trackable metadata like any other. Each deploy appends its environment's overlay:

```bash
# from prod.env
OVERLAY_DIR="dev-tools/metadata/prod"
OVERLAY_SHARED_SUBDIRS="cspTrustedSites customMetadata externalCredentials namedCredentials remoteSiteSettings"
```

---

## The contract

A file in this tree must satisfy **both** rules:

> **1. It must not also exist in a product package.**
> Two copies means directory order silently decides which wins. You will not notice until the wrong one does.
>
> **2. It must have a counterpart in every environment directory.**
> A file in `qa/` but not `prod/` is the canonical "worked in QA, broken in production" bug — and it is invisible in review, because the reviewer is looking at the file that exists.

Rule 2 is the one that gets broken. Someone adds a named credential for a new integration, tests it in QA, ships it — and production has no named credential, so the integration silently does nothing until a user reports it weeks later.

### Current enforcement, and why it is not enough

`buildDeployTargets()` warns when an overlay subdirectory is missing for the environment being deployed:

```
WARNING: Overlay subdirectory 'dev-tools/metadata/prod/namedCredentials' not found
```

That catches a missing **directory** at deploy time — late, and only at directory granularity. It does not catch a missing **file** inside a directory that exists, which is the common case.

The right fix is a CI check that compares the file lists across all four environment directories and fails the PR on any asymmetry. It is about twenty lines. It is not implemented here, and it is the highest-value item in [15](15-lessons-learned.md).

---

## What belongs, and what does not

| Belongs | Why |
| --- | --- |
| `namedCredentials/`, `externalCredentials/` | Endpoints and auth differ per environment |
| `remoteSiteSettings/`, `cspTrustedSites/` | Same |
| `customMetadata/` | Feature flags, endpoints, tuning values |
| `experiences/` | Site config carries org-specific URLs and guest-user references |

| Does not belong | Where instead |
| --- | --- |
| Anything identical in all environments | `core/` or the product package |
| Secrets | Nowhere in git. Named credentials reference them; they live in the org or a vault. |
| Anything only one product uses and does not vary | The product package |

Metadata duplicated across four directories for no reason is four places to forget.

---

## Secrets do not go here

Worth stating explicitly because the directory contains `externalCredentials/` and it looks like the natural home.

`ExternalCredential` metadata describes **how** to authenticate — the protocol, the parameter names, the principal. It does not, and must not, contain the credential value. Those are entered in the org or supplied from a secret store after deployment.

If a client secret ends up in one of these files, it is in git history, and it is in the history of every fork and clone. Rotate it; do not just delete the line.

---

## The same problem, solved the other way, in the same repo

The front-end apps face an identical problem — per-environment app ids, dataset ids, API endpoints — and solve it completely differently: the committed JSON holds **placeholders**, and CI rewrites it at build time with `jq` from GitHub Environment variables. → [08](08-frontend-app-pipeline.md)

Having both in one repository is an accident of history, and it turns out to be a useful natural experiment.

| | Directory overlay (Salesforce) | Build-time injection (apps) |
| --- | --- | --- |
| Source of truth | Files in git | GitHub Environment variables |
| Reviewable in a PR | **Yes** — a config change is a diff | No — a variable change has no diff, no author, no review |
| Reproducible locally | **Yes** — deploy the overlay | No — you need the variables |
| Add an environment | Copy a directory, fill it in | Create an Environment, set ~8 variables |
| Drift between environments | Visible: `diff -r qa/ prod/` | **Invisible** — you must open two settings pages |
| Config values in git | Yes (non-secret ones) | No |
| Files to keep in sync | 4 directories | 0 |
| Failure mode | Missing file → deploy warning | Missing variable → **empty string, silently** |

**Which aged better: the overlay.** Not because it is elegant — it is more directories and more ceremony — but because *config changes are reviewable and drift is visible*. The apps side has had more environment-specific incidents, and each one took longer to diagnose, because the evidence was in a settings page rather than in git.

The build-time approach wins on exactly one axis, and it is a real one: **no secret or endpoint is ever committed.** If your config is mostly secrets, invert this recommendation.

A hybrid — non-secret config as an overlay in git, secrets injected — is probably right for most teams, and is not what either half of this repo does.

---

## Adding a new overlay file

1. Create it in **all four** environment directories, with the correct value in each.
2. If a value genuinely does not apply somewhere, still create the file — with a safe inert value, not by omitting it. An absent file is indistinguishable from a forgotten one.
3. Confirm the type's directory is listed in `OVERLAY_SHARED_SUBDIRS` in every `dev-tools/environments/*.env`.
4. Confirm no copy remains in a product package.
5. In the PR description, say which environments were updated. The PR template asks for this.
