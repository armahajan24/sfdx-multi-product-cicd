# `core` — the shared base package

**Deploys with every product, to every environment.** This is the default package directory in `sfdx-project.json`.

Put here anything both products depend on: shared Apex services and selectors, the trigger framework, shared LWC, common objects and fields, shared permission sets.

## The rule that keeps this honest

If a change to `core` can break `product-b`, it must be tested against `product-b`. That is exactly why the PR gate deploys **every** package directory into one scratch org and runs the whole test suite — a product-scoped gate would let a `core` change pass while breaking the other product silently.

## What must not go here

| Don't put here | Put here instead |
| --- | --- |
| Anything only one product uses | `product-a/` or `product-b/` |
| Anything whose *value* differs per environment (endpoints, credentials, site config) | `dev-tools/metadata/<env>/` — see [docs/06](../docs/06-environment-config-overlays.md) |
| Org configuration you want in scratch orgs but never in a real org | `org-baseline/` |

Suggested Apex layout, mirroring the layering used throughout: `classes/controllers/`, `classes/services/`, `classes/selectors/`, `classes/other/`, `classes/tests/`.
