# `apps/` — front-end SPA monorepo

Independent React + Vite + TypeScript single-page apps published to an **embedded analytics host** (a BI platform that renders third-party apps inside an iframe against its own datasets).

These are **not** Salesforce metadata. They have their own `package.json`, their own lockfile, their own Node version, and their own pipeline. They live in this repo because they ship as part of the same product releases and are reviewed by the same people.

```
apps/
  app-one/     package.json, .nvmrc, vite.config.ts, public/manifest.json, dd.config.json
  app-two/
  ...
```

## Pipeline shape

| Stage | Mechanism |
| --- | --- |
| PR CI | `apps-ci.yml` uses a paths filter to detect which apps changed and fans out one job per changed app — lint, typecheck, test. Untouched apps cost nothing. |
| Deploy | `app-deploy.yml` is a reusable `workflow_call` workflow. Each environment is a thin caller passing `env` + `app_folder`. |
| Config | Injected at **build time** by rewriting committed JSON (`manifest.json`, `dd.config.json`) with `jq` from GitHub Environment variables, plus a generated `.env` of `VITE_*` values. |

That last row is the interesting one. It is the opposite of the Salesforce side's directory-overlay approach to the same problem — see the comparison in [docs/06](../docs/06-environment-config-overlays.md) and the full walkthrough in [docs/08](../docs/08-frontend-app-pipeline.md).

## Per-app expectations

Each app directory should contain:

- `.nvmrc` — pinned Node version; CI reads it via `node-version-file` so the runner never drifts from local
- `package-lock.json` — CI runs `npm ci`, never `npm install`
- `public/manifest.json` — host app id, proxy id, dataset mappings (placeholder values committed, real values injected)
- `dd.config.json` — RUM provider config (application id and client token injected)
- scripts: `lint`, `check-types`, `test`, `build`, `publish`
