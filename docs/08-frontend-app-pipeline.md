# 08 — Front-end app pipeline

The `apps/` directory holds React + Vite + TypeScript single-page apps published to an **embedded analytics host** — a BI platform that renders third-party apps inside an iframe against its own datasets.

They are not Salesforce metadata. They have their own `package.json`, lockfile, Node version, and pipeline. They live in this repo because they ship as part of the same product releases and are reviewed by the same people. That is a real benefit (one PR can change a Salesforce object and the app that reads it) and a real cost (a broken app build can block Salesforce work).

---

## Selective fan-out CI

```mermaid
flowchart LR
    PR["PR touching apps/**"] --> F["paths-filter<br/>which apps changed?"]
    F -->|"[]"| SKIP["nothing runs"]
    F -->|"['app-one']"| M1["check (app-one)<br/>lint · types · test · build"]
    F -->|"['app-one','app-two']"| M2["two parallel jobs"]
```

`dorny/paths-filter` emits a JSON array of the apps that changed; that array feeds a matrix. Touch one app, pay for one app.

The alternatives:

| Approach | Problem |
| --- | --- |
| Matrix over every app | Simple, wastes most of its runtime, and slows down as you add apps |
| One workflow per app | What this replaced. Drifted immediately — each copy accumulated its own fixes |
| Selective fan-out | Adding an app is one filter line plus one directory |

### `success() || failure()`

```yaml
- name: Type check
  if: success() || failure()
  run: npm run check-types
```

Without it, a lint failure short-circuits the job and you never see the type errors. You fix lint, push, wait, and *then* discover the type errors. Every subsequent step in the check job uses this, so one run reports every category of problem.

### `.nvmrc` and `npm ci`

```yaml
node-version-file: apps/${{ matrix.app }}/.nvmrc
cache-dependency-path: apps/${{ matrix.app }}/package-lock.json
```

CI reads the app's own `.nvmrc`, so the runner cannot drift from local. And `npm ci`, never `npm install` — `ci` fails when the lockfile disagrees with `package.json`, which is exactly the signal you want.

---

## Build-time configuration injection

The deploy workflow rewrites committed JSON with `jq` before building:

```bash
jq --arg appId "$APP_ID" --arg proxyId "$PROXY_ID" --arg datasetId "$DATASET_ID" \
   '.id = $appId | .proxyId = $proxyId | .datasetsMapping[0].dataSetId = $datasetId' \
   public/manifest.json > public/manifest.tmp.json
mv public/manifest.tmp.json public/manifest.json
```

The committed manifest holds placeholders. Real ids come from **GitHub Environment variables**, so promoting between tiers is a variable change rather than a code change.

Three files get this treatment:

| File | Injected | Source |
| --- | --- | --- |
| `public/manifest.json` | Host app id, proxy id, dataset ids | Environment `vars` |
| `rum.config.json` | RUM application id, client token, env tag | `vars` + secret |
| `.env` | `VITE_*` values compiled into the bundle | `vars` |

### The honest comparison

This is the *opposite* of how the Salesforce half solves the same problem — a directory overlay committed per environment ([06](06-environment-config-overlays.md)). Having both in one repo is an accident of history and a useful natural experiment.

**Build-time injection wins on:** no endpoint or id ever committed; adding an environment touches no files; zero files to keep in sync.

**It loses on:** a config change has no diff, no author, and no review; local reproduction of a production build is impossible without the variables; drift between environments is invisible until you open two settings pages side by side; and a missing variable becomes an **empty string, silently** — the build succeeds and the app is broken at runtime.

That last one is the killer. `${{ vars.HOST_APP_ID }}` for a variable that does not exist is `""`. `jq` cheerfully writes it. The app deploys and fails in the browser. A guard step asserting every required variable is non-empty before the build is about ten lines and is not implemented here.

---

## `VITE_*` variables are public

Anything prefixed `VITE_` is **compiled into the bundle** and shipped to every browser. It is not a secret and cannot be made one.

| Fine as `VITE_*` | Never |
| --- | --- |
| App id, proxy id | API keys with write access |
| Public feature-flag client key | Database or warehouse credentials |
| Public API base URLs | Anything you would not paste into a public gist |

The RUM **client token** is intentionally public — that is its design, it is write-only telemetry ingest. The RUM **API key**, used server-side for sourcemap upload, is not, and lives in a secret used only by the CI step.

---

## Sourcemaps

```bash
rum-ci sourcemaps upload ./build/assets \
  --service "$APP_NAME" --release-version "$VERSION" \
  --minified-path-prefix "https://${PROXY_ID}.${HOST_ASSET_DOMAIN}/assets"
```

Without this, every production stack trace is minified and worthless — you get `t.J is not a function` at `index-4f2a.js:1:88214`.

`--minified-path-prefix` must exactly match the URL the browser loads assets from. Getting it wrong is silent: the upload succeeds, and traces stay minified. Verify by triggering one deliberate error after the first deploy to a new environment.

---

## Why the analytics host complicates things

Apps run **inside the host's iframe**, on the host's domain, against the host's datasets. Consequences that shape the code:

- **Dataset ids are environment-specific**, hence the manifest injection. A production build pointed at a QA dataset looks completely normal and is completely wrong.
- **Cross-site cookies.** RUM config needs partitioned cookies to work in a third-party iframe context at all.
- **Local development needs a proxy.** A dev-server middleware proxies data requests to the real host so you can develop against real data without publishing.
- **Publishing is a CLI that expects a human.** Some host CLIs prompt interactively even in `--yes` mode; the usual workaround is piping keystrokes. It is fragile — a CLI update changes the prompt and the pipeline hangs until timeout. Prefer a genuine non-interactive flag if the vendor has one.

---

## Local development

```bash
cd apps/app-one
npm ci
npm start            # dev server
npm run check-types
npm run test
npm run build
```

`npm run publish` requires host credentials and should generally be left to CI. A local publish is an unreviewed deploy.
