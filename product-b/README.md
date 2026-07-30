# `product-b` — product-specific package

Metadata for **product B only**. Deployed alongside [`core`](../core/README.md); never deployed with `product-a`.

Structurally identical to [`product-a`](../product-a/README.md) — the two exist to demonstrate that the pipeline is parameterized by product, not duplicated per product. Adding a third is a new `PRODUCT_C_DIRS` entry and a branch, not a new set of scripts. See [docs/14](../docs/14-operational-runbook.md).

Its Experience Cloud site is `product-b-site`.
