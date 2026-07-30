# 14 — Operational runbook

> Procedures. Each is a checklist, not an essay.

---

## Add a new environment

Adding a tier should be a config change. If it turns into a code change, the abstraction has leaked — file it.

1. **`dev-tools/environments/<env>.env`** — copy the closest existing tier and edit `ORG_ALIAS`, `TEST_LEVEL`, `OVERLAY_DIR`, and the publish/seed flags.
2. **`dev-tools/metadata/<env>/`** — copy an existing overlay directory and set the correct value in **every** file. Do not omit files that do not apply; give them an inert value. → [06](06-environment-config-overlays.md)
3. **Branches** — `<env>-product-a`, `<env>-product-b`.
4. **GitHub Environments** — `<env>-product-a`, `<env>-product-b`, with reviewers if this tier needs approval.
5. **Secret** — `SF_AUTH_URL_<ENV>` (`./dev-tools/print-auth-url <alias>` → [10](10-org-auth-and-secret-rotation.md)).
6. **`release-<env>.yml`** — copy `release-qa.yml`, change the branches, tier, and environment names. About 40 lines, entirely mechanical.
7. **Verify** — merge something trivial and confirm it deploys.

---

## Add a new product

1. `product-c/` package directory, added to `sfdx-project.json`.
2. In **every** `dev-tools/environments/*.env`: `PRODUCT_C_DIRS="product-c"` and `PRODUCT_C_SITE="product-c-site"`.
3. Branches `qa-product-c`, `uat-product-c`, `prod-product-c`.
4. A job in each release workflow, plus matching GitHub Environments.
5. Add `product-c` to the PR gate's `paths` filter, and to `preflight-diff.yml` / `preflight-validate.yml` branch lists.
6. Experience site directories under each `dev-tools/metadata/<env>/experiences/`.

No script changes: `buildDeployTargets()` resolves `PRODUCT_C_DIRS` by name.

---

## A production deploy failed

**Nothing was deployed.** Salesforce deployments are atomic per request — a failed deploy changes nothing. Do not panic-deploy something else.

1. **Read the actual error.** Open the failed job, find the `sf project deploy start` output. The useful line is usually a component name plus a message, not the exit status.
2. **Classify it:**

| Error type | Meaning | Action |
| --- | --- | --- |
| Test failure | Code is broken, or a test depends on org state | Fix and re-run the pipeline |
| Component failure | Metadata invalid in *this* org | Often a missing dependency or a picklist value that exists elsewhere |
| Coverage below 75% | Org-wide floor not met | See below |
| `INVALID_GRANT` / auth | Credential expired | Rotate → [10](10-org-auth-and-secret-rotation.md) |
| Timeout | Deploy exceeded `--wait` | The deploy may still be running server-side — check before retrying |

3. **On timeout, check before retrying.** `sf project deploy report --target-org prod` — a second deploy while the first is running is how you get a genuinely confusing org state.
4. **Re-run** the workflow once the cause is fixed. Re-running the job is safe; the deploy is idempotent.

### Coverage below 75%

Salesforce blocks the deploy. Options, best first:

1. Write real tests for the uncovered code in this release.
2. If uncovered legacy code is the cause, that is what `coverage-support/` is for — and it is debt, so record it. → [02](02-repository-layout.md)
3. Check whether the deploy is running fewer tests than you think. `dev-tools/temp/test-classes.txt` in the run artifacts lists exactly what was passed.

---

## Rolling back a production deploy

**There is no rollback.** Salesforce deployments are atomic but not reversible.

"Rollback" means deploying the previous state forward:

```bash
git checkout prod-product-a
git revert <merge-commit-sha> -m 1
git push
```

The pipeline deploys the reverted state, with its own full test run — so the recovery takes as long as a normal release.

**What a revert cannot undo:**

| Change | Recoverable by revert? |
| --- | --- |
| Apex, LWC, flows, layouts | Yes |
| A deleted field | **No** — the data is gone. Restoring the field gives you an empty field. |
| A deleted object | **No** |
| A picklist value removed from records | **No** |
| Data changed by a post-deploy script or flow | **No** |

Which is the real reason the preflight diff matters: **it is your rollback plan.** Reading it before merging is cheaper than any recovery afterwards. → [07](07-preflight-diff-and-validate.md)

---

## Rotate an expired credential

Full procedure in [10](10-org-auth-and-secret-rotation.md). Short version:

```bash
sf org login web --alias prod        # as the CI service account, in an incognito window
./dev-tools/print-auth-url prod      # paste into SF_AUTH_URL_PROD
clear && printf '\033[3J'
```

Re-run the failed workflow and check the `Report org identity` step shows the org you expect.

---

## The PR gate is failing for everyone

Almost always one of three things:

1. **Dev Hub scratch org limit reached.** Leaked orgs from failed runs. `sf org list --all`, then delete the expired ones. This presents as "org creation fails immediately" and looks like a broken pipeline rather than a quota problem.
2. **Dev Hub credential expired.** → [10](10-org-auth-and-secret-rotation.md)
3. **A managed package version became unavailable.** Vendors do deprecate versions. → [12](12-managed-packages-in-scratch-orgs.md)

---

## Sandbox refresh

A refreshed sandbox is a **new org**. Its credential is invalid immediately, and the failure arrives on the next deploy with no obvious link to the refresh.

Make this part of the refresh procedure, not an afterthought:

1. Re-authenticate as the CI service account: `sf org login web --alias uat`
2. `./dev-tools/print-auth-url uat` → update `SF_AUTH_URL_UAT`
3. Re-apply anything sandbox refresh does not carry: the CI user's permission sets, named credential secrets, remote site settings.
4. Deploy the current branch to repopulate metadata.
5. Run a preflight diff against it to confirm the org and the branch agree.

---

## Adding a managed package

1. Add it to `dev-tools/packages.conf` in dependency order.
2. Add the `installedPackage-meta.xml` to `dev-tools/one-time-deploy/installedPackages/`.
3. Add any required feature to `config/project-scratch-def.json`.
4. Test with a full local rebuild: `./dev-tools/rebuild-scratch-org`.
5. Install it in QA, UAT, and production through their own upgrade paths — **the pipeline does not do this**, and code depending on it will pass CI and fail in QA until someone does. → [12](12-managed-packages-in-scratch-orgs.md)

---

## Regenerating seed data

```bash
./dev-tools/export-seed-data uat
git diff -- data/          # read it, do not skim it
./dev-tools/import-seed-data scratch   # verify the round trip before committing
```

Exported records are real customer data until sanitized. → [11](11-scratch-org-data-seeding.md)

---

## Quarterly maintenance

- [ ] Rotate all `SF_AUTH_URL_*` secrets before they expire
- [ ] `sf org list --all` — delete leaked scratch orgs
- [ ] Review `coverage-support/` — is it shrinking?
- [ ] Review `dev-tools/.diff-ignore` — is every entry still justified?
- [ ] Compare overlay directories: `diff -rq dev-tools/metadata/qa dev-tools/metadata/prod` (expect value differences, not missing files)
- [ ] Check PR gate duration against last quarter
- [ ] Refresh `org-baseline/` against production
- [ ] Update pinned action and CLI versions, deliberately, in one PR you watch
