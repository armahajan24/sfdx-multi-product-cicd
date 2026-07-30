# Environment config overlays

One directory per environment. Everything whose **value** differs per org lives here, and nowhere else.

```
dev-tools/metadata/
  scratch/    qa/    uat/    prod/
    cspTrustedSites/
    customMetadata/
    experiences/
      product-a-site/  product-a-site.site-meta.xml
      product-b-site/  product-b-site.site-meta.xml
    externalCredentials/
    namedCredentials/
    remoteSiteSettings/
```

`dev-tools/metadata` is registered as a package directory in `sfdx-project.json` so this tree is source-trackable like any other metadata.

## The contract

A file in this tree must satisfy **both** rules:

1. It must **not** also exist in a product package (`core/`, `product-a/`, `product-b/`). Two copies means the deploy order silently decides which one wins.
2. It must have a counterpart in **every** environment directory. A file present in `qa/` but missing from `prod/` is the classic "worked in QA, broken in production" bug — and it is invisible in code review, because the reviewer is looking at the file that exists.

`buildDeployTargets` in `../lib/shared-functions.sh` warns when an overlay subdirectory is missing for the environment being deployed. That catches rule 2 late, at deploy time. Catching it earlier — a CI check comparing the file lists across all four directories — is the obvious improvement and is listed in [docs/15](../../docs/15-lessons-learned.md).

## What belongs here

| Type | Why it differs per org |
| --- | --- |
| `namedCredentials/`, `externalCredentials/` | Different endpoints and auth per environment |
| `remoteSiteSettings/`, `cspTrustedSites/` | Same |
| `customMetadata/` | Feature flags, API endpoints, tuning values |
| `experiences/` | Experience Cloud site config carries org-specific URLs |

## What does not

Anything whose value is the same everywhere. Put it in `core/` or the product package. Metadata duplicated across four environment folders for no reason is four places to forget.

Full rationale, and the comparison against the build-time-injection approach the front-end apps use for the same problem: **[docs/06](../../docs/06-environment-config-overlays.md)**.
