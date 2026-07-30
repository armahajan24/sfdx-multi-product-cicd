# 10 — Org authentication and secret rotation

> The pipeline works fine until one morning every production deploy fails with `INVALID_GRANT`. This page is what you need at that moment, and what you should have done beforehand.

## How CI authenticates

CI holds an **SFDX auth URL** per org, stored as a GitHub secret:

```
force://<clientId>:<clientSecret>:<refreshToken>@<instanceUrl>
```

`.github/actions/setup-sf` writes it to a temp file with `umask 077`, runs `sf org login sfdx-url --sfdx-url-file …`, and deletes the file. Every subsequent `sf` command in the job addresses the org by alias.

**That string is a full credential.** Anyone holding it has API access to that org, as that user, without a password and without MFA. Treat it exactly like a password.

---

## Auth URL vs JWT — the choice you are making

| | Auth URL (this pipeline) | JWT bearer flow |
| --- | --- | --- |
| Setup | `sf org login web`, copy one field | Connected app, self-signed cert, upload public key, pre-authorize the profile |
| Expires | **Yes** — refresh tokens die | No |
| Interactive step to rotate | Yes, a browser login | No |
| Secrets to store | One string per org | A private key + consumer key per org |
| Breaks when the user's password is reset | **Yes** | No |
| Time to first working pipeline | Minutes | An afternoon |

**JWT is the more robust choice**, and if you are building this fresh, prefer it. Nothing in this pipeline depends on the auth URL — swapping `setup-sf` to `sf org login jwt --jwt-key-file … --client-id … --username …` is a contained change.

The auth URL is here because it is what most teams actually start with, and because the rotation problem it creates is worth documenting rather than hiding. If you adopt it knowingly, put a calendar reminder on rotation. If you adopt it unknowingly, you will find out at 9am on a release day.

---

## Use a dedicated service account

Not a person's login. Ever.

A pipeline authenticated as a named human breaks when that person changes their password, gets MFA re-enrolled, changes teams, or leaves — and the failure arrives with no obvious connection to the cause.

```
ci-automation@example.com
```

| Property | Requirement |
| --- | --- |
| License | Salesforce (full), not a limited license — it needs deploy and setup access |
| Profile / permissions | Modify Metadata Through Metadata API, or Modify All Data. Deploys need broad rights; there is no minimal-privilege deploy user. |
| Password policy | Never expires, if your org policy permits. A password expiry silently invalidates every refresh token. |
| MFA | Exempt via the "Waive MFA for exempt users" permission where policy allows. MFA and an unattended refresh token are in tension. |
| Login IP ranges | If your org restricts by IP, GitHub-hosted runners have no stable IP. Either relax it for this profile or use self-hosted runners. |
| Ownership | Owned by the team, credentials in a shared vault, not one person's password manager |
| Offboarding checklist | Listed explicitly, so "deactivate all their accounts" does not take out CI |

Deactivating this user breaks every environment at once. That is worth a comment on the user record.

---

## Rotation runbook

**Symptom:** deploys start failing at the authentication step.

```
ERROR running org display: This org appears to have a problem with its OAuth configuration.
INVALID_GRANT: expired access/refresh token
```

### 1. Sign in as the service account

Not as yourself. If you authenticate as yourself, the pipeline runs as you, and it breaks the next time *your* password changes.

```bash
sf org login web --alias prod
```

Use an incognito window — a normal browser will silently reuse your own session and you will not notice until later.

### 2. Harvest the auth URL

```bash
./dev-tools/print-auth-url prod
```

Which prints the org identity, then one line:

```
  Org:  ci-automation@example.com  @  https://example.my.salesforce.com

  Paste the line below into the GitHub secret for this tier:

force://PlatformCLI::5Aep8...@example.my.salesforce.com
```

Confirm the username and instance URL are the ones you intend **before** copying. This is the step where the QA credential ends up in the production secret.

<details>
<summary>The raw command, if you prefer it</summary>

```bash
sf org display --json --verbose --target-org prod
```

Take the `sfdxAuthUrl` field. Note that this also dumps a live access token, the instance URL, and the username into your scrollback — which then ends up in a screenshot, a pasted snippet, or your shell history. That is the only reason the wrapper exists.
</details>

### 3. Update the GitHub secret

```
https://github.com/your-org/your-repo/settings/secrets/actions
```

Update the matching secret:

| Org | Secret |
| --- | --- |
| Dev Hub | `SF_AUTH_URL_DEVHUB` |
| QA | `SF_AUTH_URL_QA` |
| UAT | `SF_AUTH_URL_UAT` |
| Production | `SF_AUTH_URL_PROD` |

Paste it directly into the field. Not through a chat window, not through a notes app, not through email.

### 4. Clear your terminal

```bash
clear && printf '\033[3J'
```

And if your shell records history, remove the entry.

### 5. Verify

Re-run the failed workflow. The `Report org identity` step in `setup-sf` prints the username and org id it authenticated as — check it is the org you meant.

---

## Why refresh tokens die

| Cause | Notice you get |
| --- | --- |
| The user's password was reset | None |
| Org session settings changed (timeout, "lock sessions to IP") | None |
| An admin revoked OAuth tokens in Setup → Connected Apps → OAuth Usage | None |
| The connected app was uninstalled or its policies changed | None |
| The user was deactivated or frozen | None |
| The org was refreshed (sandboxes) | The org is a new org |
| Very long inactivity, depending on org policy | None |

The pattern: **no notice.** The first signal is a failed deployment, usually at the worst time.

Mitigations:

- **Rotate on a schedule** — quarterly, before you need to. Fifteen minutes planned beats forty minutes unplanned during a release.
- **Refresh sandbox credentials as part of the sandbox refresh procedure**, not afterwards when someone notices.
- **A scheduled canary workflow** that authenticates to each org weekly and fails loudly. Perhaps thirty lines of YAML, and it converts a release-day emergency into a Tuesday ticket. Not implemented here; it should be.

---

## Troubleshooting

| Error | Cause | Fix |
| --- | --- | --- |
| `INVALID_GRANT: expired access/refresh token` | Token revoked or expired | Rotate |
| `auth-url is empty` | Secret missing, misnamed, or a fork PR | Check the name; fork PRs never get secrets |
| `INVALID_LOGIN: Invalid username, password, security token` | Wrong org or user | Re-authenticate as the service account |
| `Namespace registry / no Dev Hub` | Dev Hub secret points at a non-Dev-Hub org | Enable Dev Hub, or fix the secret |
| Auth succeeds, deploy fails on permissions | Service account lacks Modify Metadata | Fix the profile or permission set |
| Auth succeeds locally, fails in CI | Org restricts login by IP range | Relax for this profile, or self-host runners |
| `print-auth-url` reports no `sfdxAuthUrl` | Org was authenticated by a method storing no refresh token (JWT, access-token-only) | Re-authenticate with `sf org login web` |

---

## Hygiene rules

1. **Never `echo` an auth URL.** Not to debug, not "just this once". CI logs are retained and readable by everyone with repo access.
2. **Never `set -x` around the auth step.** `setup-sf` passes the value via the environment for exactly this reason — it never appears in a rendered command line.
3. **One secret per org.** Sharing one across tiers means a QA rotation can break production, and a leaked QA credential is a production credential.
4. **Rotate on offboarding.** Anyone who could read repository secrets could read every org credential.
5. **Never commit a webhook URL either.** `NOTIFY_WEBHOOK_URL` is a credential: anyone holding it can post to your channel as your pipeline. A committed webhook is a public webhook, in every fork and clone, forever — and deleting the line does not remove it from history. Rotate it instead.
6. **Prefer a read-only account for preflight**, and a deploy account for releases. See the scoping tradeoff in [09](09-github-repository-bootstrap.md#step-5--secrets).
