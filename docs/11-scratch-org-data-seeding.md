# 11 — Scratch org data seeding

> Getting realistic data out of a real org and into an empty one, without shipping customer records to GitHub.

A fresh scratch org has no data. Most Apex worth testing needs some, and most UI worth demoing needs a lot. This page covers extraction, sanitization, loading, and the ordering problems that make it harder than it looks.

---

## First: how much do you actually need?

The instinct is to seed a realistic dataset. Resist it. **Every record is loaded on every scratch org build, including every pull request**, so seed data is a permanent tax on your CI runtime.

Three tiers, in dependency order:

| Tier | Examples | Mechanism |
| --- | --- | --- |
| **1. Setup and identity** | User roles, permission sets, groups, queues, content libraries, custom settings | **Setup Apex** — tree import cannot create most of these |
| **2. Reference data** | Countries, product catalogues, rate tables, config records | Tree import, or Apex if automation must fire |
| **3. Transactional samples** | A handful of accounts, contacts, cases | Tree import |

For a CI gate, the right answer for tier 3 is usually **a handful** — enough for tests to have something to query, not enough to demo. If you need a rich dataset for demos, build it in a long-lived scratch org, not in the PR gate.

---

## Extraction

```bash
./dev-tools/export-seed-data uat
```

Which runs, per query in `data/queries/*.soql`:

```bash
sf data export tree \
  --target-org uat \
  --query "SELECT Name, Type, Industry, ... FROM Account WHERE Type = 'Customer' LIMIT 20" \
  --plan --prefix seed --output-dir .
```

### `--plan` is the flag that makes this work

Without it you get flat JSON files with **raw org Ids** in every lookup field. Import into a different org and it fails on the first relationship, because none of those Ids exist there.

With `--plan`, `sf` emits:

- a **plan file** listing objects in insertion order with `saveRefs` / `resolveRefs`
- **per-object files** using `@reference` placeholders instead of Ids

```json
{
  "attributes": { "type": "Contact", "referenceId": "Contact_Primary_Northwind" },
  "FirstName": "Avery",
  "AccountId": "@Account_Northwind"
}
```

The import resolves `@Account_Northwind` to whatever Id the target org assigns. The object graph survives the trip.

### Source org: not production

Prefer a sandbox or UAT org. Exporting from production should require a reason you can say out loud, because the moment those records land on your disk you own them.

### Query rules

- **Narrow `WHERE`, explicit `LIMIT`.** You are choosing your CI runtime.
- **Never select `Id`**, audit fields, or `OwnerId`. `export tree` drops Ids, but audit and ownership fields reference users that will not exist in the target and leak real names.
- **Traverse relationships** (`Account.Name`) so references resolve.
- **Export related objects in one run.** Separate runs cannot share references.

---

## Sanitization — the part that matters

> **Records exported from a real org are real customer data until you clean them.**
>
> Sanitize before the first `git add`, not after. Once it is in git history, removing it is a history rewrite affecting every clone and fork — not a delete.

`export-seed-data` runs a first pass with `jq`:

- rewrites every email to `@example.com`
- strips `Id`, `OwnerId`, `CreatedById`, `CreatedDate`, `LastModifiedById`, `LastModifiedDate`, `SystemModstamp`

**That is a helper, not a guarantee.** It cannot recognise:

- a real person's name in `FirstName` / `LastName`
- a phone number, address, or account number in a text field
- PII in a `Description` or `Notes` field
- a real company name in `Account.Name`
- anything in a custom field it has never heard of

So the workflow is:

```bash
./dev-tools/export-seed-data uat
git diff --stat -- data/
git diff -- data/          # read it. Do not skim it.
```

If the diff is too large to read, you exported too much. That is a useful forcing function.

### A safer default: generate, don't extract

For most CI purposes, **synthetic data written by hand beats sanitized production data.** It is smaller, it is stable, it has no privacy exposure, and it can be crafted to exercise the edge cases you actually care about. The committed `data/Account.json` and `data/Contact.json` in this repo are synthetic for exactly that reason.

Extract from a real org when you need realistic *shape* — an odd distribution, a specific record-type mix, data that reproduces a bug. Not by default.

---

## Loading

```bash
./dev-tools/import-seed-data scratch
```

```bash
sf data import tree --plan data/seed-plan.json --target-org scratch
```

Wired into both `rebuild-scratch-org` and `ephemeral-org-test`, after metadata deploy, permission set assignment, and setup Apex — in that order, because seeding requires the objects to exist, the user to have access, and the setup records to be there.

### Limits

| Limit | Value |
| --- | --- |
| Records per file | **200** |
| Records per plan | **2,000** |

Approaching either means you are seeding too much for a CI gate. Trim the queries first. If you genuinely need more, `sf data import bulk` handles large volumes via the Bulk API, at the cost of a longer runtime and no `@reference` resolution — you must load parents, query their Ids, and rewrite children yourself.

---

## Ordering, and everything that goes wrong

This is where seeding actually fails. In rough order of frequency:

### 1. Child before parent

The plan file's array order **is** the insertion order. A `Contact` entry before its `Account` entry fails, and the error names a field, not the ordering.

### 2. Required fields that differ between orgs

The source org's page layout made a field optional; the target's validation rule makes it required. Only shows up on insert.

### 3. Validation rules and required-field triggers

Seed data is inserted through the normal save path — every validation rule and trigger fires. Data that is historically valid may be rejected by a rule added since.

Options: fix the data, exclude the object, or seed it with Apex that can bypass automation via a trigger-handler flag. This is the concrete reason `TriggerHandler` in `core/` supports a bypass — see [02](02-repository-layout.md).

### 4. Record types and picklist values

A record type or picklist value present in the source and absent in the target fails the insert. Tree files reference record types **by Id**, which is org-specific — strip `RecordTypeId` and set it in Apex by DeveloperName, or ensure the record type ships in your metadata.

### 5. Ownership and user lookups

`OwnerId` pointing at a user who does not exist in the scratch org. Strip it; records default to the running user. Same for any custom `Lookup(User)`.

### 6. Person Accounts

If enabled, `Account` and `Contact` interact in ways tree import handles poorly. Usually easier in Apex.

---

## Apex or data files? The decision rule

**Use setup Apex when:**

- the record must run through triggers, flows, or validation to be correct
- it is a setup object tree import cannot create — `UserRole`, `Group`, `Queue`, `ContentWorkspace`, custom settings, permission set assignments
- it depends on runtime state — the running user, the org id, today's date
- creating it needs branching logic ("only if this feature is enabled")

**Use `data/*.json` when:**

- it is plain transactional data with a stable shape
- a non-developer should be able to change it without writing Apex
- you want byte-identical records across many orgs

This repo uses both: `dev-tools/lib/script-files/apex/` for tiers 1–2, `data/` for tier 3.

Setup Apex must be **idempotent** — it runs on every build, including re-runs against a half-built org. Query before you insert, always.

---

## Alternatives when this outgrows you

| Approach | Good for | Cost |
| --- | --- | --- |
| **Org shape** (`sf org create shape`) | Reproducing org *configuration* — features, settings, licences | Config only, no data. Complements this; does not replace it. |
| **Sandbox seeding / seed templates** | Realistic volumes in a full sandbox | Sandbox-only, long refresh cycles, not usable for scratch orgs |
| **SFDMU and similar migration tools** | Complex graphs, upserts, external-id matching, large volumes | Another dependency in the CI path; more capable than tree files |
| **Apex `@TestSetup` in the tests** | Unit test data | Per-test, not org-wide. Correct for unit tests, useless for demos. |
| **Synthetic generation in Apex** | Volume testing, governor-limit testing | Write and maintain a generator |

**A rule that stays true at every scale:** unit tests should create their own data in `@TestSetup` and must not depend on seed data. Tests that depend on seeded records fail mysteriously whenever the seed changes, and the failure never points at the seed.

Seed data is for the *org* — manual testing, demos, integration checks. Not for the test suite.
