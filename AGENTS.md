# Project Agents.md Guide

This is a [MoonBit](https://docs.moonbitlang.com) project.

You can browse and install extra skills here:
<https://github.com/moonbitlang/skills>

## Project Structure

- MoonBit packages are organized per directory; each directory contains a
  `moon.pkg` file listing its dependencies. Each package has its files and
  blackbox test files (ending in `_test.mbt`) and whitebox test files (ending in
  `_wbtest.mbt`).

- Test-file kinds: `_test.mbt` is blackbox (public API only, in the
  `*_test` package dirs such as `engine_test/`, `expr_test/`);
  `_wbtest.mbt` is whitebox and lives inside the package it tests (e.g.
  `expr/lexer_wbtest.mbt` — used where token-level content must be seen).
  Corpus data lives in `*_test` data files, never inline.

- In the toplevel directory, there is a `moon.mod` file listing module
  metadata.

## Coding convention

- MoonBit code is organized in block style, each block is separated by `///|`,
  the order of each block is irrelevant. In some refactorings, you can process
  block by block independently.

- Try to keep deprecated blocks in file called `deprecated.mbt` in each
  directory.

## Tooling

- `moon fmt` is used to format your code properly.
  **Toolchain: match the pin.** The repo formats and compiles against the
  toolchain in `.moonbit-version` (`0.10.19+97801ee1b` = moon CLI
  `0.1.20261029`), which CI installs. Formatting with an older toolchain
  leaves the tree unformatted; formatting with a newer one may introduce
  migrations the pin does not cover. Before bumping the pin, run the
  three-target suite against the new toolchain and land the bump together
  with the full `moon info && moon fmt` output in one standalone commit.

- The repo pins its MoonBit toolchain via `.moonbit-version`; the install
  script takes that moonc-style version directly
  (`curl ... | bash -s -- "$(cat .moonbit-version)"`). `mooncakes.io` builds
  documentation with the **latest** toolchain, not the pin — so source must
  keep compiling on latest even while the pin stays put. That is why the
  `try?` syntax is gone (removed upstream in October 2026) and why test
  packages must import core packages explicitly.

- `moon ide` provides project navigation helpers like `peek-def`, `outline`, and
  `find-references`. See $moonbit-agent-guide for details.

- `moon info` is used to update the generated interface of the package, each
  package has a generated interface file `.mbti`, it is a brief formal
  description of the package. If nothing in `.mbti` changes, this means your
  change does not bring the visible changes to the external package users, it is
  typically a safe refactoring.

- In the last step, run `moon info && moon fmt` to update the interface and
  format the code. Check the diffs of `.mbti` file to see if the changes are
  expected.

- Run `moon test` to check tests pass. MoonBit supports snapshot testing; when
  changes affect outputs, run `moon test --update` to refresh snapshots.

- Prefer `assert_eq` or `assert_true(pattern is Pattern(...))` for results that
  are stable or very unlikely to change. For snapshot tests that record
  structured debugging output, derive `Debug` and use `debug_inspect`, rather
  than deriving `Show` for debugging. For solid, well-defined results (e.g.
  scientific computations), prefer assertion tests. You can use
  `moon coverage analyze > uncovered.log` to see which parts of your code are
  not covered by tests.

## Testing and verification

- Every behavior change ships with tests in the same commit; new syntax and
  semantics must enter the safety net, not just pass existing suites.

- **Dual-engine parity**: any feature reachable from the expr front end or the
  legacy dialect must run identically on Walk and Vm — same values AND same
  error messages (NaN-aware). Keep the parity suites
  (`engine_test/vm_parity_test.mbt`, stability, budget parity) green; a
  mismatch means a real dispatch bug, never a tolerated difference.

- **Three targets**: after changes touching evaluation, the value model,
  memory/serialization, or the VM, run `moon test` on all of `native`,
  `wasm-gc` and `js` (`moon test --target native|js`; default is wasm-gc).
  Budget-guard numbers are tuned for moonrun's fixed stack — lowering them is
  a security change.

- **Snapshot vs assertion**: prefer `assert_eq`/explicit expectations for
  stable results; use snapshot-style `inspect` for structured debug output.
  Beware constant folding when asserting (an expression like `42 + 1` is a
  single folded constant — assert final values, not source shapes).

- **Typed values**: `IntVal(50)` and `NumVal(50.0)` print identically, so
  assertions on evaluation results cannot see the type. Use explicit kind
  assertions (match `IntVal(_)` vs `NumVal(_)`, see `expr_test/typed_test.mbt`)
  whenever the int/float distinction matters (overflow, `/` vs `%`, `type()`).

- **Test builtins through the standard dialect, not just legacy.** The legacy
  lexer only produces `NumVal`, so a builtin that matches on `NumVal` works
  there and silently misbehaves under `eval_expr`, where integer literals are
  `IntVal`. That is how `sort` returned integer arrays unsorted and `get`
  returned the fallback for every integer index — both passed the legacy-path
  tests for as long as they existed. Any builtin that inspects value kinds or
  orders values needs a case in `engine_test/typed_builtin_test.mbt` (standard
  dialect, both engines, explicit kinds); legacy-path coverage alone is not
  coverage.

- **Budgets**: verify budget behavior per engine (node/token limits at parse,
  `max_depth` at eval on BOTH engines, step budget at allocation points) and
  that budget error messages match the legacy wording exactly
  ("expression is too large (more than N nodes)", "expression is too deeply
  nested", "expression is too deep (more than N levels)", "memory budget
  exceeded").

## Error and semantics conventions

- The engine has three evaluation entries with distinct error contracts:
  `Engine::eval` (Jexl legacy, JS semantics), `Engine::eval_expr` (expr
  front end, Eval mode — typed runtime errors such as
  "invalid operation: int + string"), and `Engine::eval_expr_checked` (expr
  front end, Compile mode — static checker errors such as
  "invalid operation: + (mismatched types int and string)" or
  "unknown name x"). Do not blur them: Eval mode must stay dynamic, strict
  checks belong to the checked entry.

- **expr alignment**: new expr-front-end behavior must match expr-lang
  (v1.17.8) as verified against its source and probes; deviations are only
  acceptable as documented cuts (see docs/expr-gap-analysis.md and the
  divergence notes in docs/coverage-vs-expr.md).

- **Legacy isolation**: the Jexl legacy path is locked by its corpus and
  suites; shared-code changes must not alter legacy observable behavior. The
  typed-value discriminator is structural: the legacy lexer only produces
  `NumVal`, so "an operand is or contains `IntVal`" is the runtime signal
  that expr typed semantics apply — keep that property intact.

- Parse errors carry "parse error at L:C: message"; Compile-mode checker
  errors carry expr's FileError layout ("msg (L:C)" + source line + caret
  column, operator/condition/call positions as in expr). Exception: the
  engine-level env-whitelist error "unknown name x" has no position (it
  walks the lowered legacy AST, which carries none).

## Performance

- Benchmarks: `moon bench -p engine_test` (wasm-gc), add
  `--target native|js` for the other hosts; 10×N runs, mean ± σ. The current
  Walk-vs-Vm dataset lives in docs/coverage-vs-expr.md §7.

- Perf-sensitive changes (VM dispatch, evaluator hot paths) should report
  before/after bench numbers in the commit message; treat changes within σ as
  noise and say so. The per-instruction depth check is gated (zero cost at
  default budgets) — do not regress that property.

- Debugging the VM: `evaluator.disassemble(program)` prints every instruction
  with decoded constants and jump targets (see expr_test/opcode_test.mbt for
  expected output shapes).

## Playground (browser WASM)

- `playground/` is a self-contained browser test page: `index.html` plus the
  built `mbel.wasm`. The wasm entry is the `playground/web` package, which
  exports 16 functions (see `playground/mbel.abi.json` for the manifest with
  every signature): the stateless entries `eval_expr` / `eval_jexl` /
  `eval_checked` (each `(expr, env, engine)` where `engine` is `"walk"` or
  `"vm"`), `eval_with_limits` (per-call budgets),
  `eval_with_functions` (`(code, env, funcs_json, mode, engine)` — `mode`
  is `"eval"`, `"checked"` or `"legacy"`; the env doubles as the custom
  functions' default bindings), `describe_functions` (`(funcs_json)` →
  resolved signature list), the session lifecycle `create_session` /
  `eval_session` / `describe_session` / `configure_session` /
  `release_session`, the manifest introspection `describe_abi` /
  `abi_layout`, and `dump_ast` / `disassemble`. Failures return the
  `$error` envelope with `$code` (see the manifest's `errorCodes`) and
  `$pos` where a position exists. `web.mbt` mirrors `cmd/main`'s canonical
  serializer and env parsing (kept in sync by hand; main packages cannot
  be imported); the manifest itself is generated from `mbel.abi.json` by
  `tools/gen_abi_mbt.py` (`playground/web/manifest_generated.mbt` — do not
  edit by hand).

- Custom functions file (format v1: `{version, functions: [{name,
  params?, body, description?}], env?}`) is loaded by the page's 🧩
  card; `params` may be omitted (auto-extracted from the body), `env`
  is a page-level example environment the engine ignores. Validation is
  authoritative on the wasm side (`parse_user_functions` + engine
  checks, atomic); the page persists the file in localStorage and
  restores it on load. For repeat calls against one function set prefer a
  **session** (`create_session` once, then `eval_session` per call) — it
  amortises registration; with 200 functions the stateless path costs
  ~0.475 ms per call (~106× a session call). See
  docs/{en,zh}/functions.md → "Expression-defined functions" and
  `playground/functions.example.json`.

- Two artifacts ship, both described by `playground/mbel.abi.json` and
  verified in CI by `tools/check_abi.mjs` (`--cabi` for the MVP one):
  `playground/mbel.wasm` (wasm-gc, js-string builtins — JS hosts) and
  `playground/mbel-cabi.wasm` (wasm MVP target — any host; strings cross
  as UTF-16LE pointers, u32 char count at `ptr-4`). The C-ABI string
  convention and the one real trap (the engine owns all linear memory and
  bump-allocates over host-written scratch, so hosts must re-write input
  strings before every call) are documented in `playground/mbel-cabi.md`;
  runnable Python/Rust/Node embedders live in `tools/bindings/`, and
  `docs/{en,zh}/wasm-embedding.md` is the embedder-facing page.

- Rebuild and deploy both artifacts (release):

  ```
  moon build --target wasm-gc --release
  cp _build/wasm-gc/release/build/playground/web/web.wasm playground/mbel.wasm
  moon build --target wasm --release
  cp _build/wasm/release/build/playground/web/web.wasm playground/mbel-cabi.wasm
  node tools/check_abi.mjs && node tools/check_abi.mjs --cabi
  ```

- String interop relies on js-string builtins; keep the three sides in sync:
  `use-js-builtin-string: true` and the explicit `exports` list in
  `playground/web/moon.pkg`; the JS compile options
  `builtins: ["js-string"]` with `importedStringConstants: "_"` in the page
  script; and the `__moonbit_time_unstable.now` stub (UInt64 **Unix
  milliseconds** — JS hosts must return a BigInt; the engine converts ms
  to its internal nanosecond unit itself, so passing nanoseconds
  overflows int64)
  the page provides because linking the builtin package pulls in moonrun's
  time FFI. A plain CLI build (`cmd/main`) is not browser-instantiable — it
  only exports `_start` and imports `__moonbit_fs_unstable.*`.

- Serve the directory over HTTP (`python3 -m http.server` inside
  `playground/`; never `file://`). Browsers need js-string builtins support:
  Chrome/Edge 130+, Firefox 134+, Safari 18.4+.

## Workflow and contribution

- Feature work happens on the worktree branch (`feat/4.4-language-frontend`
  in `../mbel-44`), merged to `main` fast-forward only when the full safety
  net is green (see Version management). Branch names for parallel work:
  `feat/<stage>-<slug>` or `fix/<slug>`.

- Keep commits small, focused, and green (each commit passes `moon test`);
  use conventional prefixes with the stage where relevant: `feat(stage4.4.x)`,
  `fix(...)`, `docs(...)`, `refactor(...)`. Docs/metadata may land directly
  on `main`; functional code does not.

- **Gates.** Two independent gates enforce the above. The commit gate
  (`.githooks/pre-commit`, installed per clone with
  `git config core.hooksPath .githooks`) runs `moon check` plus `moon test`
  on the default target; IT DOES NOTHING UNTIL `core.hooksPath` IS SET, and
  a fresh clone has no gate. CI (`.github/workflows/ci.yml`) runs the full
  three-target matrix on every push to `main` and every pull request, plus
  the `abi` job (rebuilds and checks both wasm artifacts — js-string and
  C-ABI — against the manifest and the time contract in
  `tools/check_abi.mjs`) and the `notices` job (`tools/check_notices.mjs`:
  Apache-2.0 LICENSE, both upstream MIT attributions, SPDX headers on
  every file `THIRD_PARTY_NOTICES.md` lists as covered). Never
  run `moon fmt` as part of a gate — the pinned toolchain's formatter
  rewrites unrelated files.

- Resource-gate observability: `Engine::budget_stats()` reports how often
  each budget was hit (`nodes`, `nesting`, `depth`, `steps`, `memory`,
  `value_nesting`, `flatten_depth`) and `reset_budget_stats()` clears the
  counters. Budget *messages* are contract-locked and must not gain extra
  text — expose new detail through the stats, never by editing the message.

- An embedder that feeds unbounded dynamic `matches` patterns should call
  `Engine::clear_caches()` on its own schedule; the pattern caches are
  capacity-bounded (256 compiled / 64 failed) as a backstop, not as a
  retention policy.

- API changes (public signatures, new entry points) must: run `moon info`
  and review the `.mbti` diff before committing; update README and
  `CHANGELOG.md` in the same change. Regenerated `.mbti` churn for
  pre-existing packages is not committed (repo convention) — only first-time
  files for new packages are tracked.

- Deprecated code moves to `deprecated.mbt` per package, with the replacement
  named in a comment.

## Dependencies and platform notes

- The module depends only on `moonbitlang/core`. Adding a dependency requires
  it to work on native/wasm-gc/js; prefer pure MoonBit implementations.
  FFI/host injection (e.g. a future regexp backend) needs an explicit,
  documented API boundary and must not break the other targets.

## Version management and releases

- Semantic versioning (SemVer). Before 1.0: a MINOR bump delivers a milestone
  (each stage-4.x landing, a new API surface); a PATCH bump ships fixes and
  documentation or behavior corrections. 1.0 is the first stable release,
  decided at the strict-engine gate (stage 4.4.5).

- `version` in `moon.mod` is the single source of truth. Release tags are
  annotated and named exactly `v<version>`; never create ad-hoc tags (the
  historical `v0.2.0-stable` at cc288c8 is drift — move it to the matching
  release commit or delete it at the next release).

- `main` is always releasable. Functional work lands on `main` only through a
  feature branch merged fast-forward after the full safety net passes
  (`moon test` on native, wasm-gc and js, parity suites included). Direct
  commits on `main` are limited to docs/metadata.

- Release checklist (run on `main`):
  1. `moon test` green on native, wasm-gc and js.
  2. Bump `version` in `moon.mod` and add a `CHANGELOG.md` entry in the same
     commit. The ABI manifest carries that same version: bump
     `engineVersion` in `playground/mbel.abi.json`, regenerate with
     `python3 tools/gen_abi_mbt.py`, rebuild both wasm artifacts, and
     confirm `node tools/check_abi.mjs` plus `--cabi` still pass. Sync the
     Rust crate when its vendored artifact changes: copy
     `playground/mbel-cabi.wasm` and `playground/mbel.abi.json` into
     `crates/mbel-wasmtime/wasm/`, bump the crate version in
     `crates/mbel-wasmtime/Cargo.toml` and `WASM_SHA256` in
     `crates/mbel-wasmtime/src/lib.rs`, regenerate
     `crates/mbel-wasmtime/tests/fixtures/parity.json` with
     `node tools/gen_rust_parity_cases.mjs`, and run
     `cargo test --locked --manifest-path crates/mbel-wasmtime/Cargo.toml`.
  3. `moon package` and inspect the publish zip.
  4. Annotated tag `v<version>` on the bump commit, pushed to the remote.
  5. GitHub Release for that tag (`gh release create v<version> --notes-file
     …`, notes from the CHANGELOG section). A tag without a release is a hole
     in the published history — 0.5.3 and 0.5.4 shipped without one.
  6. `moon publish` — before the first registry publish, fill `repository`
     and `description` in `moon.mod`.

- Agent rule: never bump `version`, add a tag, or publish unless the user
  asks; when asked, keep `moon.mod`, `CHANGELOG.md` and the tag consistent in
  one commit.
