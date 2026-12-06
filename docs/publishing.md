# Publishing and release verification

Module: JingLan0v0/jmespath.
Repository: https://github.com/JingLan0v0/moonbit-jmespath

Use the existing account session; never commit or paste credentials.json.

Latest observed release: **0.1.30**, published on 2026-12-06 with 200 OK.
Independent extraction and exact-version registry-consumer checks passed in
both build modes. See [release evidence](acceptance.md#short-circuit-work-budget-verification-0130).

1. Keep moon.mod and model.mbt version() identical. Published versions cannot be
   overwritten; preserve older releases for comparison.
2. Use toolchain.json. Format and regenerate interfaces when needed, then run
   `node scripts/verify.mjs` for the debug/release builds, tests, official
   suite and Windows PowerShell check.
3. Review git diff --check, generated interfaces, limits and changelog. Push
   normal commits to main and verify Windows/Ubuntu CI on that commit.
4. Run ./scripts/moon.ps1 publish --dry-run (or moon publish --dry-run).
   This pinned CLI may exit nonzero for a server **202 Accepted / Dry run
   completed successfully**. That response is only a preflight, not publication.
   Inspect _build/publish/ and confirm credentials, toolchains, caches, .git and
   _build contents are excluded.
5. Formal publication: ./scripts/moon.ps1 publish. Require a registry success
   response; install the exact version in a fresh consumer and exercise query,
   bounded serialization and batch APIs. Record evidence in acceptance.md.
6. A timeout is ambiguous. Check the exact registry version before retrying.
   Never infer publication from login or dry-run output.

Only the verified version in acceptance.md should be described as published.
GitHub main may include later documentation-only evidence commits.
