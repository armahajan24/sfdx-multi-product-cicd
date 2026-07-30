# 13 — Observability and notifications

## What the pipeline tells you, and where

| Signal | Where | Audience |
| --- | --- | --- |
| Pass/fail per stage | GitHub Actions run | The author |
| Job summary — files changed, test counts, reminders | Run page (`$GITHUB_STEP_SUMMARY`) | Reviewers |
| Preflight diff | Artifact, 30-day retention | Reviewers, auditors |
| Apex test results | Artifact, 14-day retention | Whoever is debugging |
| Deploy start/finish | Chat webhook | The team |
| Runtime errors in the apps | RUM provider | Whoever is on call |

---

## Job summaries

`$GITHUB_STEP_SUMMARY` renders Markdown at the top of the run page. Cheap, and far more useful than making people expand log groups.

The preflight diff writes the changed-file count and the first hundred filenames straight into the summary, so a reviewer can see the shape of a deploy without downloading anything:

```
### Preflight diff vs `prod`

**7** metadata file(s) would change in the target org.
```

Production deploys write the Flow-activation reminder there too, because a manual step announced in one place is a manual step nobody sees.

---

## Notifications

`notify()` in `dev-tools/lib/shared-functions.sh` posts to a webhook read from `NOTIFY_WEBHOOK_URL`.

Two rules it follows:

**1. The webhook URL comes from the environment. Always.**

A webhook URL is a credential — anyone holding it can post to your channel as your pipeline. Committed to a tracked file, it is public: in every clone, every fork, and every copy of the git history, and deleting the line later does not remove it. If that has already happened, **rotate the webhook**; do not just delete the line.

**2. A failed notification never fails a deployment.**

```bash
curl --silent --show-error --max-time 15 ... || logWarning "Notification delivery failed (ignored)."
```

A chat outage must not fail a production release. `--max-time` matters as much as the `||` — a hanging webhook without a timeout will consume the job's entire budget.

### What is worth notifying

| Notify | Do not notify |
| --- | --- |
| Deploy started / finished, per environment | Every PR gate run — that is what checks are for |
| Deploy failures, with a link to the run | Successful scratch org builds |
| Production successes, with the Flow reminder | Anything that fires more than a few times a day |

Notification fatigue is real and it is one-directional: once a channel is noisy, people mute it, and the one message that mattered is the one they miss. The bar should be "someone would want to be interrupted for this".

---

## Artifacts as an audit trail

The preflight diff artifacts are the record of what each production deploy changed. Thirty days is a reasonable retention; extend it if you have a compliance requirement, because reconstructing "what did release 47 actually change in the org" from git alone is not possible — git shows source changes, not org changes.

Test results are retained on **both** pass and fail (`if: always()`). Uploading only on failure is the intuitive choice and the wrong one: comparing a failing run against the last passing one is a common debugging move, and it needs both.

---

## Front-end observability

The apps ship RUM (real user monitoring) configured at build time — [08](08-frontend-app-pipeline.md).

Three parts that must all be right:

1. **Config injection.** `rum.config.json` gets its application id, client token, and environment tag from the deploying Environment. A production build tagged `qa` puts production errors in the wrong bucket, and nobody notices until an incident.
2. **Sourcemap upload.** Without it every production trace is `t.J is not a function` at `index-4f2a.js:1:88214`.
3. **`--minified-path-prefix` matching the real asset URL.** Getting it wrong is silent — the upload succeeds and traces stay minified. Verify by triggering a deliberate error after the first deploy to a new environment.

### Privacy

RUM providers capture user interactions and can capture session replays. In an app rendering customer data, that is a data-protection decision, not a technical one. At minimum: mask user input, mask action names, and confirm the retention policy is one your organisation has actually agreed to.

---

## What is missing

An honest list, because this is the thinnest area of the pipeline.

| Gap | Consequence |
| --- | --- |
| **No deployment history dashboard** | "When did this last deploy?" means scrolling Actions runs |
| **No DORA metrics** | Deployment frequency, lead time, change failure rate, and MTTR are all derivable from the data already in GitHub, and none are collected |
| **No auth-expiry canary** | Credential expiry is discovered by a failed release. A weekly workflow that authenticates to each org would convert that into a Tuesday ticket. → [10](10-org-auth-and-secret-rotation.md) |
| **No Apex runtime monitoring** | Salesforce debug logs and platform events are not surfaced anywhere. A failing scheduled job is invisible to this pipeline. |
| **No alert on pipeline duration regression** | The PR gate getting 15 minutes slower happens gradually and nobody notices until it is intolerable |

The canary is the highest value per line of YAML by a wide margin.
