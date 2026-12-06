# Publishing and release verification

Module: JingLan0v0/jmespath.
Repository: https://github.com/JingLan0v0/moonbit-jmespath

Use the existing account session; never commit or paste credentials.json.

Latest observed release: **0.1.30**, published on 2026-12-06 with 200 OK.
See [release evidence](acceptance.md#short-circuit-work-budget-verification-0130).
Source version 0.1.31 adds the reusable commands below; its publication is
pending validation.

## Source checks and archive audit

Use the toolchain in `toolchain.json`, Node.js and Python 3.10 or newer
(CI uses Python 3.13.17). `MOON_BIN` and `PYTHON_BIN` can name executables;
each value is an executable path, including spaces, without shell arguments.
The helper uses `moon` and `python` on PATH by default. When using the local
Windows toolchain selected by `scripts/moon.ps1`, set these before the Node
consumer command:

```powershell
$toolchain = Get-Content toolchain.json -Raw | ConvertFrom-Json
$env:MOON_HOME = (Resolve-Path ("../.tools/moonjmes-" + $toolchain.moonbit_install_version)).Path
$env:MOON_BIN = Join-Path $env:MOON_HOME "bin/moon.exe"
```

1. Keep `moon.mod` and `model.mbt`'s `version()` identical. Published
   versions cannot be overwritten.
2. Run `moon fmt`, `moon info --target js` and
   `node scripts/verify.mjs`. Review the diff and interfaces. Push a normal
   commit and require Windows/Ubuntu CI on that exact source SHA.
3. Run `./scripts/moon.ps1 publish --dry-run` (or `moon publish --dry-run`).
   A server **202 Accepted** is a preflight, not publication. CLI versions
   differ in their exit status and extra response text; inspect the actual
   server result rather than relying on an old message.
4. Audit the ZIP produced by Moon against the source commit:

```sh
python -B scripts/verify-package.py --source FULL_SOURCE_SHA
```

The source SHA defaults to HEAD. The archive path and version default to the
selected commit's `moon.mod`. Use `--archive PATH` for another local ZIP.
The auditor requires a full commit SHA and the complete non-hidden regular
source file set. It permits CRLF conversion for UTF-8 text; binary files must
match exactly. It rejects unsafe or colliding paths, links, unexpected files,
credentials/cache/build paths, damaged members and oversized archives.
Limits are 32 MiB compressed, 4,096 files, 8 MiB per file and 64 MiB total
uncompressed data.

A successful audit extracts into a fresh `_build/package-audits/` directory
and prints `PACKAGE_AUDIT_SUMMARY` with the receipt path. Receipts bind the
source commit, module, version, archive SHA-256 and file count. This is an
integrity audit; the extracted package still needs the engineering checks
appropriate to the release. Package documents are a snapshot at packaging
time.

## Formal publication and real installation

After the source/CI, archive and extraction checks pass, publish:

```powershell
./scripts/moon.ps1 publish
```

Require the actual registry success response. A timeout is ambiguous: inspect
the exact registry version before retrying. Login and a dry-run response do
not establish publication.

Then run the version-independent consumer entry point:

```sh
node scripts/verify-registry-consumer.mjs --source FULL_SOURCE_SHA
```

This command audits the ZIP again, obtains its public-API fixture from the
audited extraction, creates an empty module and declares the exact registry
version. It runs `moon check` to resolve/download the dependency before
comparing all installed bytes with the ZIP, then runs the fixture in debug
and release. Expected versions come from the source manifest; missing,
duplicate or wrong output markers fail verification.

Each attempt receives its own `_build/registry-consumers/` directory,
command log and `summary.json`. A failed attempt does not replace an earlier
successful attempt. The report distinguishes the tool checkout SHA/dirty
state from the release source SHA and records fixture and archive hashes.
It copies no dependency cache or credentials and uses no local override.

The fixture covers ordinary queries, exact equality/membership budgets and
recovery, logical values and pipe contexts, the historical three-request
parser crash input, and bounded serialization. The command requires an
archive containing `test_support/registry_consumer/` (0.1.31 onward).
Older releases retain their historical acceptance evidence.

GitHub may later contain documentation-only publication records. To audit
that immutable ZIP after such a commit, supply its original source SHA;
comparing the ZIP with a newer documentation commit must fail.

## CI and local regression scope

Default full verification runs offline failure tests of these tools and
runs the public-API fixture against source in both modes. It does not fetch
the current version from the registry before that version has been published.
The real-install command is an explicit post-publication check.

```sh
python -B scripts/test_package_audit.py
node --test scripts/registry-consumer.test.mjs
```

Record external results in [acceptance.md](acceptance.md). Passing source
tests, archive integrity and a real installation are separate evidence.
