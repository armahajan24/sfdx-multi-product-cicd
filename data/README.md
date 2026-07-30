# Seed data

Everything in this directory is **committed and public**. Treat it accordingly.

| File | Purpose |
| --- | --- |
| `seed-plan.json` | The import plan — object order and reference resolution |
| `Account.json`, `Contact.json` | Synthetic records in SFDX tree format |
| `queries/*.soql` | Extraction queries used by `dev-tools/export-seed-data` |

## The one rule

**Records exported from a real org are real customer data until you sanitize them.** Sanitize before the first `git add`, not after — once it is in git history, removing it is a rewrite, not a delete.

`dev-tools/export-seed-data` performs a first pass (drops Ids and audit fields, rewrites email domains to `example.com`), but it is a helper, not a guarantee. Read the diff before committing.

Full procedure, ordering rules, and the tree-vs-bulk decision: **[docs/11 — Scratch org data seeding](../docs/11-scratch-org-data-seeding.md)**.

## Regenerating

```bash
./dev-tools/export-seed-data uat     # extract from an upstream org into this folder
./dev-tools/import-seed-data scratch # load into a scratch org
```

## Limits worth knowing

`sf data import tree` caps at **200 records per file** and **2,000 records per plan**. If you are approaching either number, you are seeding too much for a CI gate — trim the queries, or move to `sf data import bulk` and accept the longer runtime.
