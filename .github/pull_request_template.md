## What changed

<!-- One or two sentences. What does this do, and why? -->

## Ticket

<!-- Link to the tracking issue. -->

## Deployment notes

<!-- Delete the lines that don't apply. Anything left here is a promise to the person who merges this. -->

- [ ] Requires a **manual post-deploy step** (activating a Flow, a setup toggle, a data fix) — described below
- [ ] Adds or changes **environment-specific config** (`dev-tools/metadata/<env>/`) — and the counterpart exists in **every** environment folder
- [ ] Adds a **new managed package dependency** (`dev-tools/packages.conf`)
- [ ] Changes **seed data** (`data/`) — and the records are synthetic
- [ ] Changes the **pipeline itself** (`.github/`, `dev-tools/`)

Manual steps required:

<!-- e.g. "Activate FlowName in production after deploy." Salesforce deploys flows inactive. -->

## Checklist

- [ ] Built a scratch org from scratch (`./dev-tools/rebuild-scratch-org <product>`) and it succeeded
- [ ] All tests pass locally (`./dev-tools/run-all-tests`)
- [ ] New Apex classes have a corresponding test class that asserts behaviour, not just coverage
- [ ] User-facing strings come from Custom Labels, not hard-coded text
- [ ] No credentials, org ids, endpoints, or real customer data in the diff

## For PRs into `uat-*` or `prod-*`

- [ ] I downloaded the **preflight diff artifact** and read `diff-summary.txt`
- [ ] Every file in that diff is one I intended to change

> The diff is generated against the live target org, so it catches the thing source review cannot: changes someone made directly in the org that this deploy would silently overwrite. See [docs/07](../docs/07-preflight-diff-and-validate.md).
