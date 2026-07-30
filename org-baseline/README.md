# `org-baseline` — production-shaped org configuration

**Scratch orgs and CI only. Never deployed to QA, UAT, or production.**

A scratch org is not your production org. It has none of the record types, page layouts, queues, roles, sharing rules, or picklist values that accumulated in production over years — so code that works in a scratch org can still fail in production, and vice versa.

This package holds a curated approximation of that production configuration, so the ephemeral-org PR gate tests against something production-*shaped* rather than something empty. It is the difference between "the tests passed" and "the tests passed in an org that resembles the one we deploy to."

## Enforcement

Nothing in SFDX prevents deploying this to production. The safeguard is that `org-baseline` appears **only** in `dev-tools/environments/scratch.env`, and in no other environment file. If you add it elsewhere, you have removed the safeguard.

## Keeping it accurate

It drifts. Production changes and this does not. Two mitigations, both imperfect:

1. Refresh it periodically by retrieving the relevant metadata from production (`sf project retrieve start`) and committing the delta.
2. Watch the preflight diff — see [docs/07](../docs/07-preflight-diff-and-validate.md). A recurring unexpected diff on the same metadata usually means this package has fallen behind.

See also [`coverage-support`](../coverage-support/README.md), the other CI-only package.
