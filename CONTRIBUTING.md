# Contributing

AsKept is early. `docs/IMPLEMENTATION_PLAN.md` is the source of decisions. A change that contradicts it should change the plan in the same work.

## Licence of contributions

The code is under the Unlicense (the root `LICENSE`). By submitting a contribution to the code, you dedicate that contribution to the public domain under the same terms, to the extent you can. If you cannot do that, or you do not want to, do not submit it.

The specification under `spec/` is under CC0 1.0 (`spec/LICENSE`). A contribution to the specification is made under CC0.

Brand assets under `Branding/` are not open. Do not add names, logos, or artwork there unless you hold the rights.

## Tests

`swift test --package-path Packages/AsKeptKit` should pass, and `Scripts/check-core-purity.sh` should pass. Date behaviour comes from the vectors in `spec/test-vectors/`. Change a vector only when the specification changes, and say why. Tests must not read the clock, the time zone, the locale, or a random source.
