# Contributing

This is a reference implementation, so contributions that make the *reasoning* clearer are as valuable as ones that make the *code* better.

## Especially welcome

- **Corrections.** If an `sf` command here is wrong, deprecated, or has drifted with a CLI release, that's the highest-value fix in the repo — bad commands destroy trust faster than missing features.
- **Counter-experience.** "We tried the overlay approach and it broke at N environments" is worth a docs section.
- **Adapters.** The same architecture on GitLab CI, Azure Pipelines, or Bitbucket.
- **The gaps in [docs/15](docs/15-lessons-learned.md).** They are listed precisely so someone can close them.

## Ground rules

1. **Never commit a real identifier.** No org ids, `04t` package version ids, usernames, instance URLs, webhook URLs, dataset ids, or customer data. Placeholders only: `your-org`, `example.com`, `04txx0000000000AAA`.
2. **Data files must be synthetic.** Anything under `data/` is committed and public. See [docs/11](docs/11-scratch-org-data-seeding.md) for the sanitization rules — they exist because exported records are real customer data until you clean them.
3. **Shell scripts must pass `bash -n`**, and `shellcheck` if you have it.
4. **Document the tradeoff, not just the mechanism.** Every design choice here has a cost. If you add one, say what it costs.
5. **Keep the reusable layer reusable.** New environments should be a new `dev-tools/environments/<env>.env` and a thin release workflow — not a copy of an existing script.

## Adding an environment or a product

Both are single-page procedures in [docs/14 — Operational runbook](docs/14-operational-runbook.md). If your change makes either of them longer, that's a signal the abstraction is leaking.

## Testing your change

```bash
bash -n dev-tools/*                       # shell syntax
npm run lint                              # LWC/Aura lint
./dev-tools/rebuild-scratch-org product-a # the real end-to-end check
./dev-tools/run-all-tests
```

There is no way to unit-test a deploy pipeline meaningfully. Building an org from scratch is the test.
