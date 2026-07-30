# Scratch org setup Apex

Anonymous Apex run against every freshly-built scratch org, by both `dev-tools/rebuild-scratch-org` and `dev-tools/ephemeral-org-test`.

## Two rules

**1. Files run in filename order.** Hence the numeric prefixes. Ordering is real: user and role setup has to complete before anything that creates portal users or owned records.

**2. Every script must be idempotent.** They run on every build, including re-runs against a partially-built org. Query before you insert. A script that throws on second run turns a recoverable build into a rebuild.

## Failure handling

`executeApexFile` in `../shared-functions.sh` checks the JSON response, not just the exit code — `sf apex run` exits 0 for Apex that compiled fine and then threw. A script that fails here fails the build, deliberately: an org seeded halfway is worse than no org, because the tests that follow fail for reasons that have nothing to do with the change under test.

## Apex or data files?

The decision rule is in the header comment of `02-CreateReferenceData.apex`, and in [docs/11](../../../../docs/11-scratch-org-data-seeding.md). Short version: Apex when the record needs automation to fire or is a setup object; data files when it is plain transactional data someone non-technical might want to edit.
