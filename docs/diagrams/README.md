# Diagrams

Standalone Mermaid sources. The same diagrams appear inline in the docs; these are here for reuse in slides, wikis, and presentations.

| File | Shows | Used in |
| --- | --- | --- |
| `pipeline-overview.mmd` | The whole system — repo, CI, scripts, orgs | [01](../01-architecture.md) |
| `branch-matrix.mmd` | Branch → environment → org promotion | [03](../03-branching-and-environments.md) |
| `ephemeral-org-gate.mmd` | The PR gate, step by step | [04](../04-pr-validation-ephemeral-orgs.md) |
| `preflight-diff.mmd` | How the "plan" step is constructed | [07](../07-preflight-diff-and-validate.md) |

## Rendering

GitHub renders ```` ```mermaid ```` fences in Markdown natively, which is why the docs embed them inline rather than linking images.

For a PNG or SVG:

```bash
npx -y @mermaid-js/mermaid-cli -i pipeline-overview.mmd -o pipeline-overview.svg
```

Or paste into <https://mermaid.live>.

## Editing

Keep these in sync with the inline copies in the docs. Two sources of truth for a diagram is the same problem as two sources of truth for anything else — and a stale architecture diagram is worse than none, because people believe it.
