# 12 — Managed packages in scratch orgs

> Package install time decides whether ephemeral-org CI is possible at all. This is the least glamorous page here and probably the highest-leverage.

## Why this determines your CI architecture

A scratch org starts with no managed packages. Your code depends on them. So every scratch org build must install them first.

`sf package install` runs one package per call, and each takes as long as it takes. For a realistic enterprise set — a large industry package plus four or five extensions — that is **20 to 40 minutes**, before your own metadata deploys and before a single test runs.

Add that to every pull request and one of two things happens: people stop opening pull requests, or someone makes the gate optional. Either way you no longer have a gate.

**Getting this down to a couple of minutes is what makes the whole ephemeral-org approach viable.** If your PR gate is too slow, look here before anywhere else.

---

## Two strategies

Both driven by `dev-tools/packages.conf`, so the package set is declared once:

```bash
./dev-tools/install-packages scratch                    # metadata (default)
./dev-tools/install-packages scratch --mode install     # sf package install
```

### Strategy A — `installedPackage` metadata (default, recommended for CI)

Commit one small XML file per package and deploy the directory as a unit:

```
dev-tools/one-time-deploy/installedPackages/
  ExampleNamespace.installedPackage-meta.xml
```

```xml
<?xml version="1.0" encoding="UTF-8"?>
<InstalledPackage xmlns="http://soap.sforce.com/2006/04/metadata">
    <versionNumber>1.0</versionNumber>
    <activateRSS>false</activateRSS>
</InstalledPackage>
```

The **filename is the namespace prefix**. One deployment installs the whole set.

```bash
sf project deploy start --target-org scratch \
  --source-dir dev-tools/one-time-deploy \
  --test-level NoTestRun --wait 60
```

| Pro | Con |
| --- | --- |
| One deployment for all packages, typically 2–5 minutes | No installation-key support in a form safe to commit |
| Declarative and diffable — a package change is a PR | Less control over upgrade behaviour |
| Version pinned in source | Not every package installs cleanly this way |
| Consistent with how everything else deploys | Errors are less specific than `package install` errors |

### Strategy B — `sf package install`

```bash
sf package install \
  --package 04txx0000000000AAA \
  --target-org scratch \
  --installation-key "$PKG_KEY_PROTECTED" \
  --wait 60 \
  --publish-wait 20 \
  --no-prompt \
  --security-type AdminsOnly \
  --upgrade-type Mixed
```

| Flag | Meaning |
| --- | --- |
| `--package` | The **`04t`** subscriber package *version* id. Not the `033` package id — that identifies the package, this identifies the version. |
| `--wait` | Minutes to wait for installation. Be generous; a timeout leaves a half-installed org. |
| `--publish-wait` | Minutes to wait for the version to become *available* to this org — a distinct, earlier phase that surprises people. |
| `--installation-key` | For protected packages. From an environment variable, never a literal. |
| `--security-type` | `AdminsOnly` for CI. `AllUsers` grants access to every profile, which changes your permission surface. |
| `--upgrade-type` | `Mixed` (default), `DeprecateOnly`, or `Delete`. Matters on upgrade, not first install. |

| Pro | Con |
| --- | --- |
| Installation keys, from secrets | 20–40 minutes for a realistic set |
| Explicit upgrade control | One call per package |
| Precise, actionable error messages | Sequential — no parallelism |
| Works for every package | |

### Recommendation

**Strategy A for CI and scratch org builds. Strategy B when a package needs an installation key, when you need upgrade control, or when A does not work for that package.**

Mixing is fine: the metadata directory for most packages, `--mode install` for the awkward one.

---

## Finding a version id

From an org that already has the packages:

```bash
sf data query --use-tooling-api --target-org prod --json --query "
  SELECT SubscriberPackage.Name,
         SubscriberPackage.NamespacePrefix,
         SubscriberPackageVersionId,
         SubscriberPackageVersion.MajorVersion,
         SubscriberPackageVersion.MinorVersion
  FROM InstalledSubscriberPackage"
```

Or retrieve the metadata form directly:

```bash
sf project retrieve start --metadata InstalledPackage --target-org prod
```

Or take it from the vendor's install URL — `/packaging/installPackage.apexp?p0=04t…`.

---

## Dependency order

Packages install in the order listed in `packages.conf` and the order is load-bearing: an extension package installed before its base fails.

```
example-core-package    | 04txx0000000000AAA | -                 | Base
example-extension-pack  | 04txx0000000000BBB | -                 | Needs the base
example-protected-pack  | 04txx0000000000CCC | PKG_KEY_PROTECTED | Key from a CI secret
```

Order is not always documented by vendors. When in doubt, install into a throwaway org one at a time and record what worked.

---

## Scratch org features must satisfy the packages

A package can require org features, editions, or settings. `config/project-scratch-def.json` must provide them:

```json
{
  "edition": "Enterprise",
  "features": ["Communities", "PersonAccounts", "Knowledge"],
  "settings": { "communitiesSettings": { "enableNetworksEnabled": true } }
}
```

**The failure mode is misleading.** A missing feature usually surfaces as an install error naming a *component* — "Cannot create field X on object Y" — not the feature. When an install fails for no apparent reason, check the feature list before anything else.

Some features are also licence-limited on the Dev Hub. `"FinancialServicesUser:5"`-style entries request a quantity, and requesting more than your Dev Hub has fails org creation, not package install.

---

## Failure modes

| Symptom | Cause | Fix |
| --- | --- | --- |
| Install fails, no obvious reason | Missing scratch org feature or wrong edition | Check `project-scratch-def.json` first |
| "Package not available to this org" | Version not released, or not available to this Dev Hub | Check with the vendor; some versions are org-restricted |
| Dependency error | Wrong order in `packages.conf` | Reorder |
| Deploy of *your* metadata fails on unknown namespaced components | A package did not install before the source deploy | Check the install step actually ran and succeeded |
| Install times out | `--wait` too low | Raise it. A timeout leaves a half-installed org — rebuild rather than retry. |
| Install key rejected | Wrong key, or the env var is unset | The script fails fast when the named variable is empty |
| Works locally, fails in CI | Local org has packages from a previous build | Rebuild locally: `./dev-tools/rebuild-scratch-org` |

That last row is the sneaky one. A long-lived local scratch org accumulates state; CI always starts clean. When local and CI disagree, CI is usually right.

---

## Upgrades

Bumping a package version is a two-part change:

1. Update the `04t` id in `packages.conf` **and** the `versionNumber` in the corresponding `installedPackage-meta.xml`. Keeping them in sync is manual and easy to forget — a `packages.conf` entry pointing at a version the metadata does not install is a silent inconsistency.
2. **Existing orgs do not upgrade themselves.** New scratch orgs get the new version; QA, UAT, and production need the package installed through their own upgrade path, usually by an admin.

That second point causes a specific, recurring bug: code written against a new package version passes CI (scratch orgs have it) and fails in QA (which does not). If you are debugging "works in CI, fails in QA" and a package was recently bumped, that is your answer.

Managed package upgrades in production are not part of this pipeline and should be planned as their own release, with their own rollback conversation.

---

## Keeping the two sources in sync

`packages.conf` and `one-time-deploy/installedPackages/` describe the same list in two forms — human-readable manifest and machine-readable metadata. Nothing enforces agreement between them.

A check that parses both and fails when they diverge is perhaps fifteen lines, and it is on the list in [15](15-lessons-learned.md).
