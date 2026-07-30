# `product-a` — product-specific package

Metadata for **product A only**. Deployed alongside [`core`](../core/README.md); never deployed with `product-b`.

Which directories ship together is declared in `dev-tools/environments/<env>.env` as `PRODUCT_A_DIRS`, and nothing else enforces it — SFDX will happily deploy both products into the same org if you let it. The deploy layer is the boundary. See [docs/02](../docs/02-repository-layout.md).

Its Experience Cloud site is `product-a-site`; the deploy scripts publish it after a successful deploy.

Replace this directory with your real product package.
