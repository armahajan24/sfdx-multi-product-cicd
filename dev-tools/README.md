# `dev-tools/` — the automation layer

Every GitHub Actions workflow in this repo does the same thing: check out, install Node, authenticate an org, then **run one script from here**.

That separation is the most important structural decision in the pipeline. The YAML knows about triggers, secrets, and gates. The bash knows about Salesforce. Neither knows about the other, which means every pipeline step can be run and debugged on a laptop:

```bash
./dev-tools/deploy qa product-a       # exactly what the QA release workflow runs
./dev-tools/report-diff prod          # exactly what the preflight diff runs
```

There is no "works in CI only" path.

## Scripts

| Script | Used by | What it does |
| --- | --- | --- |
| `deploy <env> <product>` | Release workflows | The single deployment path for every environment and product |
| `validate <env> <product>` | Preflight validate | Check-only deployment — the real thing, rolled back |
| `report-diff <env>` | Preflight diff | Retrieves live org metadata over the working tree, for the inverted diff |
| `ephemeral-org-test` | PR gate | Builds a disposable org, deploys everything, seeds it, runs all tests |
| `rebuild-scratch-org [product]` | Developers | The same build, locally, with a longer lifetime |
| `run-all-tests [alias]` | Developers, CI | The Apex suite, with parsed results |
| `install-packages [alias]` | Org builds | Managed packages, two strategies |
| `export-seed-data <alias>` | Developers | Pull seed records out of an upstream org, sanitize them |
| `import-seed-data [alias]` | Org builds | Load `data/seed-plan.json` |
| `print-auth-url <alias>` | Secret rotation | Prints only the auth URL, nothing else |
| `bootstrap-github --owner --repo` | One-time setup | Branches, environments, protection rules |

## Supporting files

| Path | Purpose |
| --- | --- |
| `lib/shared-functions.sh` | The whole shared library. Sourced by every script. |
| `lib/local-config.template.sh` | Copied once to `lib/local-config.sh` (git-ignored) |
| `lib/script-files/apex/` | Idempotent setup Apex, run in filename order |
| `environments/*.env` | **The environment matrix.** Adding a tier is adding a file here. |
| `packages.conf` | Managed package manifest, in dependency order |
| `metadata/<env>/` | Environment config overlays |
| `one-time-deploy/` | Managed packages as `installedPackage` metadata |
| `invert_diff.awk` | Six lines that make the preflight diff readable |
| `.diff-ignore` | Paths excluded from the preflight diff |

## Conventions these scripts follow

1. **Commands are arrays, never strings.** No `eval`, no `exec $command`. String-built commands break on paths with spaces and are an injection vector the moment any part of them is not a literal.
2. **`sf` output is parsed, not trusted.** Salesforce commands exit 0 while reporting failure inside their JSON. Anything that matters is checked with `jq`.
3. **The library never exits on the caller's behalf.** Functions return status; scripts decide.
4. **Credentials come from the environment.** Never a literal, never an argument, never a log line.
5. **Cleanup never fails a build.** A leaked scratch org costs a Dev Hub slot. A pipeline that failed during teardown costs an afternoon.
6. **Prompts auto-approve in CI.** An interactive read in a runner is a silent timeout.

## Windows

These are bash scripts. Use Git Bash or WSL. If a Windows checkout drops the executable bit:

```bash
chmod +x dev-tools/deploy dev-tools/validate dev-tools/report-diff dev-tools/ephemeral-org-test dev-tools/rebuild-scratch-org dev-tools/run-all-tests dev-tools/install-packages dev-tools/export-seed-data dev-tools/import-seed-data dev-tools/print-auth-url dev-tools/bootstrap-github
git update-index --chmod=+x dev-tools/*
```
