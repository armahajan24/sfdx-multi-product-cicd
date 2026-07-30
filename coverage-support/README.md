# `coverage-support` — CI-only test coverage support

**Scratch orgs and CI only.**

Salesforce enforces a **75% org-wide Apex coverage** floor on production deployments. That number is org-wide, not per-change, which means a deploy of well-tested code can be blocked by untested code someone wrote years ago.

This package exists for tests that exercise legacy or hard-to-reach Apex purely so the org clears that floor.

## Read this before you use it

This is **debt, not a pattern.** A test class whose purpose is a percentage rather than a behaviour verifies nothing, and it hides exactly the code most likely to break.

Keeping it in a separate, clearly-named, CI-only package is a deliberate choice: it makes the debt countable. When someone asks "how much of our coverage is real?", the answer is a directory listing. Compare that to scattering the same classes through `core/` where they are indistinguishable from genuine tests.

The goal is for this directory to shrink. If it is growing, that is the finding.

See [docs/05](../docs/05-deployment-and-test-strategy.md) and [docs/15](../docs/15-lessons-learned.md).
