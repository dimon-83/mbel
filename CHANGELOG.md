# Changelog

All notable changes to mbel are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/); versioning is SemVer
(see AGENTS.md "Version management and releases").

## [Unreleased]

## [0.7.0] - 2027-01-02

### Added

- **Compile-once standard-dialect expressions.** `Engine::compile_expr(inst, source)`
  and `Engine::compile_expr_checked(inst, source, ctx)` parse, lower, and
  constant-fold a standard-dialect source once and return a reusable
  `Expression`. `compile_expr` uses Eval mode; `compile_expr_checked` runs
  the Compile-mode static type and strict-name checks at compile time and
  returns an expression whose `eval` is equivalent to `eval_expr_checked`
  for the same context.
  The compile-time `ctx` is only for those checks — `eval` can take a
  different runtime context. Both entries work on Walk and Vm (on Vm the
  program is compiled on the first `eval` and cached on the `Expression`),
  fail on an empty source at compile time with the standard front end's
  parse error (`parse error at 1:1: unexpected end of expression`), and
  keep their dialect when `Expression::compile` rebuilds (checked
  expressions re-check against the compile-time ctx). Standard syntax
  such as `let n = 2; nums[:n]` is now usable through a precompiled
  `Expression`.

### Fixed

- **Correct path for reusable checked standard-dialect expressions.**
  `Engine::compile_expr_checked` now checks and compiles a standard-dialect
  expression in one step. The previously used
  `check_expr_checked` + classic `Engine::compile` pairing was a dialect
  mismatch: `check_expr_checked` validates standard-dialect syntax, but
  classic `compile` still parses the v0.2 grammar, so
  `let n = 2; nums[:n]` passes the check and then fails `compile` with
  `Invalid expression token: =`, and expressions accepted by both are
  checked and run under different semantics. That pairing remains
  unsupported — existing `check_expr_checked`, classic `compile`, and the
  evaluation entries behave as before — and is now documented as a
  mismatch in the README. Use `compile_expr_checked` for a reusable,
  statically checked standard-dialect expression (or `eval_expr_checked`
  for a checked one-shot).

### Documentation

- **Complete expr MIT attribution.** `THIRD_PARTY_NOTICES.md` now also lists
  the expr-derived material that was missing from the covered-material table:
  the 105-row `TestParse` corpus (`tools/parse_corpus.txt`,
  `expr_test/parse_want_data_test.mbt`, `expr_test/parse_want_test.mbt`), the
  43-row `TestOptimize` sample (`expr_test/optimizer_sample_data_test.mbt`),
  and the seven-layout `date()` scan reproduced in
  `tools/time_oracle/main.go`. Those files carry
  `Apache-2.0 AND MIT` headers (the generators emit them), and
  `tools/check_notices.mjs` now requires them, keeps the README line pointer
  in sync, and enforces an SPDX header on every first-party code file. Docs
  (`README`, `docs/license-notes.md`, `docs/coverage-vs-expr.md`) updated to
  match.

## [0.6.1] - 2026-12-28

### Added

- **Check-only Compile-mode entry.** `Engine::check_expr_checked(inst, source, ctx)`
  runs the same parse, static type check, lowering, and strict name check
  as `eval_expr_checked` without evaluating or constant-folding the
  expression. Publish-time validation can now reject syntax/type/name
  errors without a probe value having to satisfy runtime-only operations
  such as concrete JSONPath lookups or base64 decoding.

### Documentation

- Clarified the eKuiper-compatibility contract for `cast` (fractional
  strings go through Go `ParseInt` and are rejected; numeric floats
  truncate), `date_diff` (nanoseconds, not days), and `day_of_week`
  (0-based via Go `time.Weekday`, despite eKuiper's prose saying Sunday=1).

## [0.6.0] - 2026-12-28

### Added

- **eKuiper-compatible pure builtins.** The builtin pool now includes the
  stateless/deterministic subset of eKuiper's SQL functions: math
  (`acos … conv`, 2-arg `round`), strings/regex (`endswith`, `indexof`,
  `length`, `substring`, `split_value`, `regexp_*`, `format`, …),
  arrays/objects (`array_*`, `object_*`, `sequence`, `zip`, `erase`, …),
  datetime (`format_time`, `date_calc`, `date_diff`, `day_*`, …),
  hashing (`md5`, `sha1`, `sha256`, `sha384`, `sha512`, `crc32`), JSON
  (`to_json`, `parse_json`, `json_path_*` with a JSONPath subset), and
  conversion/codec helpers (`cast`, `encode`, `decode`, `compress`,
  `decompress`, `trunc`, `chr`, `hex2dec`, `dec2hex`, `isnull`,
  `coalesce`). Timestamps follow mbel's int64-nanosecond UTC model.
  Same-name expr builtins keep expr semantics (`repeat` stays string
  repeat; the eKuiper array form is `array_repeat`; `concat` overloads
  arrays vs strings). Stateful/window/aggregate, clock/context,
  `convert_tz` and `zstd` functions are documented cuts; see
  `docs/eKuiper-functions.md`. Also exposes
  `evaluator.compile_re2_pattern` (shared RE2 translator for the
  regexp builtins) and `builtin.decode64_bytes`.
- **Reusable Rust crate `mbel-wasmtime`.** `crates/mbel-wasmtime` embeds the
  portable C-ABI wasm (`wasm/mbel-cabi.wasm`) and ABI manifest with
  `include_bytes!`/`include_str!`, compiles once with wasmtime, and gives
  each worker a `Store`/instance/scratch region with UTF-16 code-unit
  lengths, per-call input rewrite and immediate output copy, automatic
  scratch growth, raw JSON pass-through, MBEL `$code`/`$pos` error mapping,
  `Limits`, optional fuel timeout with poison semantics, and LRU-bounded
  sessions. Crate version, `engineVersion`, wasm SHA-256 and manifest are
  cross-checked at startup. Includes a 31-case parity fixture generated from
  the JS host artifact, ABI/hash gates, and CI coverage. The existing
  `tools/bindings/rust-wasmtime` example now consumes the crate.

### Documentation

- **Single-Vm engine migration plan.** `docs/proposals/0004-single-vm-engine.md`
  records the decision to converge on the bytecode Vm and retire Walk:
  benchmark/memory evidence, the compatibility window for
  `EngineMode`/`set_engine` and the wasm `"walk"` alias, and the phased
  work (lock baseline, make Vm self-contained for manual-eval operators,
  add bounded compile caching, flip the default, then delete Walk and its
  parity matrix).

## [0.5.5] - 2026-12-06

### Fixed

- **Unicode data licensing.** `evaluator/unicode_classes.mbt` redistributes a
  transcription of Unicode Character Database ranges (`Categories.txt` /
  `Scripts.txt`, via Go's `unicode` tables) for `\p{…}` / `\P{…}`. The
  Unicode License V3 requires its copyright + permission notice to travel
  with copies; the file was Apache-2.0 only with a "pending review" note, so
  the license/distribution review failed on the retained-notice condition.
  The file now carries `Apache-2.0 AND Unicode-3.0` +
  `SPDX-FileCopyrightText: 1991-2026 Unicode, Inc.`; the full V3 text ships
  in a new `LICENSE-UNICODE.txt` and in the UCD section of
  `THIRD_PARTY_NOTICES.md`; the generator (`tools/unicode_oracle`) emits that
  header so regeneration cannot drop it; and `tools/check_notices.mjs` fails
  if any part of the notice disappears.

## [0.5.4] - 2026-12-06

### Documentation

- **Licensing boundary.** `docs/license-notes.md` records how third-party
  material is classified: transcription-level ports (TomFrost/Jexl — 12
  files, `Apache-2.0 AND MIT`) versus behavioral reimplementations
  (the expr surface — `builtin/*.mbt`, `expr/check.mbt`, `expr/lower.mbt`,
  the tokenizer/parser, VM and optimizer — written against
  `builtin.go`/`checker` semantics, Apache-2.0 only). The README
  licensing section states the split and links the note;
  `tools/check_notices.mjs` fails if that link disappears.

## [0.5.3] - 2026-12-06

### Fixed

- **Prefix `not` with keyword operands.** `not true`, `not false`,
  `not nil`, `not not x` and `true and not false` were rejected with
  "unexpected keyword 'not'": the parser only treated `not` as unary
  when the operand was not a keyword. `not`/`!` now accept every operand
  start expr accepts (`not if …` / `not let …` stay parse errors, as in
  expr). The Compile-mode mismatch message also reports the operator as
  written (`invalid operation: not …` vs `! …`), matching expr.
- **Docs:** removed the stale "timezone library is UTC only" claims in
  `docs/{zh,en}/language-definition.md` and the gap analysis — `timezone()`
  has resolved the fixed-offset IANA subset since 0.5.1.
- **Third-party notices (completeness).** `ast/ast.mbt`,
  `engine/engine.mbt` and `engine/expression.mbt` are ports of Jexl
  (`lib/parser/handlers.js` AST shapes, `lib/Jexl.js`, `lib/Expression.js`)
  but still carried only `SPDX-License-Identifier: Apache-2.0`. They now
  carry `Apache-2.0 AND MIT` plus `SPDX-FileCopyrightText: 2020 Tom
  Shawver`, are listed in `THIRD_PARTY_NOTICES.md`, and the ported test
  header no longer says `jexl_test` (the package is `engine_test`). The
  Jexl CLI and differential harness (`cmd/main/main.mbt`,
  `tools/jexl_driver.js`, `tools/run_diff.sh`) point at the notices file.
  `README.md`/`README.mbt.md` gain a licensing section that points at
  `THIRD_PARTY_NOTICES.md:64` (the TomFrost/Jexl section).

### Added

- **Time-contract ABI checks.** `tools/check_abi.mjs` now asserts int64
  nanosecond units, date offsets, the `Asia/Shanghai`/`Asia/Tokyo`
  locations, the unknown-zone error, and the host stub's ms→ns
  conversion (fixed 1700000000000 ms instant) on both the js-string and
  C-ABI artifacts. CI also rebuilds and verifies the C-ABI artifact,
  which previously was neither rebuilt nor checked.
- **License-notice guard.** `tools/check_notices.mjs` (CI job `notices`)
  fails if `LICENSE` is not Apache-2.0, if
  `THIRD_PARTY_NOTICES.md` loses either upstream MIT attribution or the
  MIT grant, if any covered Jexl/expr file loses its
  `SPDX-License-Identifier: Apache-2.0 AND MIT` / upstream copyright
  header, or if a file that declares itself a Jexl port is missing from
  the covered-material table.

## [0.5.2] - 2026-11-11

### Fixed

- **ABI manifest version.** `playground/mbel.abi.json` carries the crate
  version and is baked into both wasm artifacts through the generated
  manifest, but the 0.5.1 release bumped only `moon.mod`. `describe_abi()`
  therefore reported `0.5.0` and `tools/check_abi.mjs` failed in CI. The
  manifest now tracks `moon.mod`, and the pre-commit hook rejects a commit
  where the two disagree.

## [0.5.1] - 2026-11-11

### Fixed

- **Timezone resolution.** `timezone()` now resolves a fixed-offset IANA
  subset (UTC plus the no-DST +08:00/+09:00 zones such as
  `Asia/Shanghai`, `Asia/Hong_Kong`, `Asia/Tokyo`) instead of rejecting
  every non-UTC name. The location's offset is the default the
  wall-clock fields are read in (Go's `ParseInLocation`); a numeric
  offset inside the date string still overrides it. DST-bearing zones
  remain an error, and subset-zone dates inside their historical DST era
  (e.g. Shanghai 1986-1991) diverge boundedly from tzdata.
- **Third-party notices.** Added the missing TomFrost/Jexl (MIT) entry
  and marked the nine ported source/test files
  `SPDX-License-Identifier: Apache-2.0 AND MIT` with the upstream
  copyright (`2020 Tom Shawver`).
- **WASM `now()` import contract.** The `__moonbit_time_unstable.now`
  stub is `() -> i64` Unix **milliseconds**; JS hosts must return a
  BigInt (a Number throws, and nanoseconds overflow int64). Corrected
  `playground/index.html`, `playground/mbel.d.ts`, both
  `wasm-embedding.md`, `mbel-cabi.md`, `tools/bindings/node-cabi.mjs`,
  `tools/check_abi.mjs`, and the AGENTS.md note.

## [0.5.0] - 2026-11-04

Proposal 0003 (`docs/proposals/0003-portable-c-abi-and-host-ergonomics.md`)
lands in full: mbel is now embeddable from any WebAssembly-MVP host, not
just JS engines.

### Added

- **A portable C-ABI artifact (P0).** `playground/mbel-cabi.wasm` is built
  from the same source for the `wasm` (MVP) target: no GC proposal, no
  js-string builtins, `wasi_snapshot_preview1.fd_write` +
  `__moonbit_time_unstable.now` imports (stubs are fine). Strings cross the
  boundary as UTF-16LE pointers with a `u32` character count at `ptr - 4`
  and a double-NUL terminator; the convention is self-described by the new
  `abi_layout()` export and written down in `playground/mbel-cabi.md` —
  including the one real trap: the engine owns all linear memory and
  bump-allocates over host-written scratch, so hosts must re-write input
  strings before every call. Verified end to end from Node, Python
  (`wasmtime`) and Rust (`wasmtime`); runnable examples live in
  `tools/bindings/`.
- **Structured errors (P3, absorbs proposal 0001 P5).** Every failure now
  returns `{"$error", "$code", "$pos"?}`. `$code` is one of 23 declared
  codes (`PARSE_SYNTAX`, `CHECK_TYPE`, `HANDLE_UNKNOWN`, `RUNTIME_BUDGET`,
  ...) and `$pos` carries line/col for parse and checked-mode errors.
  Hosts can branch on `$code` instead of matching message text.
- **Session handles (P2, absorbs proposal 0001 P1).**
  `create_session` registers a function set once (any mode, either
  engine, optional parameter defaults) and returns an opaque handle;
  `eval_session` evaluates against the prepared instance;
  `describe_session` reports mode, engine, resolved signatures and live
  budgets; `release_session` frees the handle. With 200 functions the
  stateless path costs ~0.475 ms per call; a session amortises that to a
  ~106× speedup. Handles are capped (`sessionLimit`, 16) and creation is
  atomic — nothing is registered on a validation error.
- **Per-call budgets (P4).** `eval_with_limits(expr, env, engine,
  limits_json)` accepts `maxNodes` / `maxDepth` / `maxSteps` /
  `allowRaise`; `configure_session` tightens a live session. Without
  `allowRaise` a request may only lower a budget relative to the compiled
  default, so a misconfiguration cannot silently disable the DoS guard.
  Budget exhaustion returns `RUNTIME_BUDGET`.
- **Embedder documentation and bindings (P6).**
  `docs/{en,zh}/wasm-embedding.md` (which artifact for which host,
  loading recipes, the versioning/compatibility policy),
  `playground/mbel.d.ts` (typed surface for the js-string artifact), and
  three runnable examples in `tools/bindings/` (Node, Python + wasmtime,
  Rust + wasmtime).

### Changed

- **The ABI manifest is now single-source and declares host requirements
  (P1, P5).** `playground/mbel.abi.json` lists both artifacts with their
  `hostRequirements` (proposal flags, imports, minimum browsers) and is
  the source from which `tools/gen_abi_mbt.py` generates
  `playground/web/manifest_generated.mbt` — `describe_abi()` returns it,
  so a host can verify the artifact it loaded without trusting the file
  layout. `tools/check_abi.mjs` verifies both artifacts (export sets,
  manifest deep-equality, `engineVersion` cross-check, smoke calls per
  signature shape including a session lifecycle).

## [0.4.1] - 2026-11-03

### Fixed

- **Documentation failed to generate on mooncakes for 0.4.0.** The registry
  builds docs with the latest MoonBit toolchain, which removed the `try?`
  syntax (`Error 3002`) and no longer auto-imports core packages inside test
  packages. All 25 `try?` sites are migrated to
  `try Ok(expr) catch { e => Err(e) }` and `expr_test` declares
  `moonbitlang/core/json` explicitly; the source now compiles on both the
  previous and the latest toolchain.

### Changed

- **Toolchain alignment.** `.moonbit-version` pins `0.10.19+97801ee1b`
  (moon CLI `0.1.20261029`, the toolchain the registry uses) instead of
  `0.10.15+943464bfa`, and CI installs exactly that build. A full
  `moon fmt` + `moon info` pass lands in the same commit: `Int` is spelled
  `Int32` in annotations and exported signatures (same width, source
  compatible), `moon.pkg` uses `pkgtype(kind: "executable")`, and the
  generated `.mbti` files are refreshed (they still carried the pre-rename
  `dexter/mbel` package path).

## [0.4.0] - 2026-11-03

### Added

- **Verified wasm ABI manifest (P0).** `playground/mbel.abi.json` describes
  the release artifact: ABI version, engine version, functions-file version,
  every export with its kind/signature, the `$error` envelope and the default
  limits. The wasm also exports `describe_abi()`, returning the same manifest.
  `tools/check_abi.mjs` checks export names/kinds against
  `WebAssembly.Module.exports`, deep-compares `describe_abi()` with the file,
  cross-checks `engineVersion` against `moon.mod`, and smoke-calls
  `eval_expr`/`eval_checked`/`describe_functions`. CI runs it on the committed
  artifact and on a fresh release build.
- **Checked user-function registration (P2).**
  `Engine::add_expression_functions_checked` type-checks every body with the
  static checker: parameters are the body's only lexical bindings, the whole
  batch is in the symbol table before checking (forward references and
  recursion work), call sites must match the exact arity (explicit or
  auto-extracted), and errors carry `function "name":` plus a body position.
  `eval_with_functions(..., mode="checked")` uses this path. Checked
  expressions also reject unknown call targets and wrong arity for registered
  functions (`unknown function f (1:1)`,
  `invalid number of arguments for f (expected 1, got 2)`).

### Changed

- `eval_expr_checked` now reports an unknown call as `unknown function <name>
  (L:C)` at check time instead of the runtime pool error
  `Jexl Function <name> is not defined.`
- **Integer-exact JSON input boundary (0002 P2a, Decision 4 = (a)).** The
  shared `json_to_value` (env JSON parsing in the wasm/CLI hosts, and the
  `fromJSON` builtin) now maps integer-valued JSON numbers within
  ±(2^53 − 1) to `IntVal` instead of `NumVal`, so environment-sourced
  integer arithmetic is exact — including Int64 wraparound on int∘int
  multiply, Go parity. `5.0` is indistinguishable from `5` at the JSON layer
  and maps to `IntVal` too; fractional numbers, NaN/±Inf, and integers at or
  beyond 2^53 stay `NumVal` (doubles alias there, so the boundary refuses to
  claim exactness). Legacy-dialect note: an `IntVal` operand takes the typed
  operator path, so `"x" + n` over an integer env value is now a type error
  (`invalid operation: string + int`) instead of string concatenation;
  purely numeric results are unchanged.

## [0.3.7] — 2026-10-15

### Added

- **`\p{…}` Unicode classes.** `matches` now supports Unicode general
  categories and scripts (`\p{L}`, `\p{Lu}`, `\p{Greek}`, `\p{Han}`,
  `\p{So}`, `\p{Any}`, the one-letter `\pL` spelling and the `\P{…}`
  negation, also inside a character class). The ranges come from Go's own
  `unicode` package (`tools/unicode_oracle` →
  `evaluator/unicode_classes.mbt`, 212 names), so agreement with expr is a
  property of the build. The Go differential corpus grew 122 → 174 cases,
  including astral letters and emoji.
- **`date()` understands Go's layouts.** It now scans expr's seven default
  layouts and applies a numeric UTC offset when the string carries one
  (RFC3339 `+08:00`, fractional seconds included), and accepts expr's call
  forms: an optional location first or last, plus a caller-supplied layout
  (`date("01/02/2024", "02/01/2006")`). A Go layout interpreter handles the
  reference elements. `now(tz)` is accepted (an instant in nanoseconds is
  location-free). A new Go differential corpus covers 27 inputs, including
  leap years, rejected dates and the RFC822/850/1123 layouts.
- `docs`/`tools` gain the two oracles and their generators, and the
  `\p{…}` cut is removed from the documented cut list, which now reads
  `(?m)`, class-internal `\D`/`\W`/`\S`, in-class `\P{…}`, `(?U)` and
  `(?i)`-scoped `(?-i)`.
- **Behavioural sample of expr's optimizer table.** `TestOptimize`'s 43
  inputs now run against mbel with env `{a: 1, b: 2, c: 3}` and must produce
  the values expr produces *with* its optimizer passes; all 43 match on both
  engines (`expr_test/optimizer_sample_test.mbt`, generated by
  `tools/gen_optimizer_sample.py`). This is the property that matters given
  the passes themselves are documented as not portable — the rewrite set is
  absent, the results are not.

### Fixed

- **An astral character corrupted every later token in the expression.**
  The lexer tracked indices into the code-point array but sliced token text
  out of the source string, which indexes UTF-16 units, so one astral
  character shifted everything after it: `len("😀") + 1` evaluated to **1**
  instead of 2, `"😀" matches "x"` failed to parse (the operator lexed as
  ` matche`), and `"😀".length` was undefined. Token text is now sliced by
  code point. This also explains an earlier false lead — astral ranges in
  character classes looked unsupported, but core handles them; the subject
  emoji had been breaking the parse.

## [0.3.6] — 2026-10-15

### Added

- **Parser shape parity harness** against expr's own `TestParse` table.
  All 105 upstream inputs are parsed by the *reference* expr parser
  (`tools/parse_oracle`, a tiny Go module over a local checkout) and the
  AST is rendered in mbel's `dump()` convention, so the expectation column
  is generated from expr rather than written by hand; mbel matches 96 and
  the other 9 are listed with a reason. This closes the parser half of the
  coverage matrix's transcription gate item.
- **More RE2 constructs now translate instead of being cut.** `\xHH` and
  `\x{H…}` are code-point escapes in RE2 and core spells those
  `\u00HH`/`\u{H…}`; `(?P<name>…)` is Go's other named-group spelling and
  is normalized to `(?<name>…)`; `\Q…\E` is rewritten as escaped literal
  text (a missing `\E` quotes to the end, as in RE2). `\x` works inside a
  character class too, including as a range end. The documented cut list
  shrinks to `\p{…}`, `(?m)`, class-internal `\D`/`\W`/`\S`, in-class
  `\Q…\E`, `(?U)` and `(?-i)` in an active `(?i)` scope. All of it is
  covered by the Go differential corpus, now 122 cases.
- **Dialect-specific `len`/`type`** — the standard dialect now reports
  expr's names and counting: `type(5.0)` is `"float"` (was `"number"`) and
  `len('👍')` is `1` code point (was 2 UTF-16 units). The front end lowers
  these two calls to a dialect-specific implementation, so the classic
  dialect keeps the JS answers (`"number"`, UTF-16 units) that its suites
  lock. This un-skips transcribed upstream rows 049/050: the want table is
  now 153 transcribed + 14 documented skips.
- **The checker type-checks array membership like expr.** Compile mode
  reports `cannot use int as type string in array` (with expr's
  `msg (L:C)` + source line + caret layout) for `1 in ["a"]`. Numbers stay
  comparable across int/float, `nil` is comparable with anything, and a
  heterogeneous array literal is typed as a plain array rather than
  rejected — which is what expr does: container literals are *typed*, not
  required to be homogeneous.
- **The checker type-checks map keys like expr.** Compile mode reports
  `cannot use int as type string in map key` for `1 in {a: 1}` (and the same
  for float/bool/nil members). That test is expr's `AssignableTo`, not
  `ComparableTo`: `nil` is comparable with everything but not assignable to a
  string key, which is why `nil in [1]` is fine while `nil in {a: 1}` is a
  compile error.
- **Resource-gate observability** — `Engine::budget_stats()` and
  `Engine::reset_budget_stats()`. The budget failure messages are a locked
  contract (`expression is too large (more than N nodes)`, …), so they gain
  no text; the counters are where the outcome of the gate becomes visible.
  Each counter is `(reason, count)` in first-hit order, with `reason` one of
  `nodes`, `nesting`, `depth`, `steps`, `memory`, `value_nesting`,
  `flatten_depth`. Ordinary errors (syntax, type, unknown name) are not
  counted, and the snapshot is a copy rather than live state. Counters are
  incremented by per-stage guards around the parse and evaluation stages of
  each entry point, so one failure counts once — including the expr
  front-end path, which the tests pin down.
- **`Engine::clear_caches()`** — drops the compiled `matches` pattern cache,
  so an embedder fed unbounded dynamic patterns can reclaim that memory on
  its own schedule instead of waiting for the engine to be dropped.
- **CI gate** (`.github/workflows/ci.yml`) — the three-target matrix
  (wasm-gc, js, native) now runs on every push to `main` and every pull
  request. The repository previously had no automated test gate at all.

### Changed

- The pre-commit hook now runs `moon check` **and** `moon test` (it ran only
  `moon check`), and `core.hooksPath` is documented as a required per-clone
  step. Previously the hook file existed but nothing installed it, so it
  never ran on any commit. `moon fmt` is deliberately excluded: the pinned
  toolchain's formatter rewrites unrelated files.
- `docs/{en,zh}/environment.md` document two boundaries of the gate that were
  previously implicit: host-registered callbacks (`add_function` /
  `add_transform` / `add_binary_op`) run outside the budget, and
  `max_steps` is an allocation budget rather than a CPU budget.

### Fixed

- **Parenthesized and brace-predicate sequences were parse errors.** The
  grammar documents parenthesized groups and predicate bodies as
  precedence-0 sequence sites, but `(` parsed exactly one expression and a
  `{…}` argument body likewise, so `(1; 2)`, `let x = (1; 2; 3); x` and
  `map(ls, { 1; 2; 3 })` were rejected. Both now parse a `let`-capable
  sequence, through one shared `parse_seq_body`.
- **Argument lists rejected a trailing comma.** `f(1,)` was a parse error
  while `{a: 1,}` was accepted and expr accepts both. `all([true, false],
  #,)` and `func(a, b,)` now parse.
- **A chained comparison of three or more operators picked the wrong
  midpoint.** The chain rewrite looked up its continuation through
  `EBinary("and", …)`, so the spelling of the synthesized node was load
  bearing: building the chain with `&&` (which expr uses, and which mbel
  itself prints for an explicit `&&`) made `1 < 2 < 3 > 4` evaluate the
  boolean result as the next operand and fail with
  `invalid operation: bool > int`. The lookup now accepts both spellings
  and the chain is built with `&&`, matching expr's shape.
- **The classic lexer cut astral characters out of string literals.**
  `unquote` stripped the quotes with `str[1:n - 1]`, where `n` counts code
  points but string slicing indexes UTF-16 units — so `"a👍b"` decoded to
  `a` plus a lone surrogate, losing everything after the character, and
  `len("👍")` was `0`. The quotes are now stripped by code point; the
  classic dialect reports `len("a👍b") == 4` and `len("👍") == 2`, matching
  JS.
- **Time and duration arithmetic produced meaningless numbers.**
  `now()` and `date()` returned milliseconds while `duration()` returned
  nanoseconds, and `+`/`-` simply added the raw values, so
  `date("2024-01-01") + duration("24h")` returned `88104067200000` and
  `now() - duration("1h")` returned a negative number — silently, with no
  error. All three now evaluate to **int64 nanoseconds** (the same unit as
  Go's `UnixNano`/`Duration`), which makes time and duration arithmetic
  exact int64 addition: `date("2024-01-01") + duration("24h")` equals
  `date("2024-01-02")` exactly. int64 rather than double because
  nanoseconds since the epoch exceed 2^53, so a double representation
  would make timestamps under ~256 ns apart compare equal. `duration()`
  keeps its nanosecond values, so the transcribed expr want-table rows
  (r102–r113) still match.
- **`in` used a stricter equality than `==`.** Array membership matched
  elements with `strict_eq`, so `1 in [1.0]` was `false` while `1 == 1.0`
  was `true` — an internal contradiction the checker did not catch,
  because expr accepts the expression (numbers are comparable). Membership
  now uses the operator's equality under the typed value model, while the
  dynamic/legacy path keeps `strict_eq` so no legacy behaviour moves.
  Comparison stays exact int64 (`9007199254740993 in [9007199254740992]`
  is `false`).
- **`in` now tests map keys.** `"foo" in {foo: 0}` returned `false` because
  `in_op` only handled strings and arrays; it now checks key membership for
  objects, matching expr and JS object `in` (so the legacy dialect gains the
  same answer rather than a divergent one — the legacy corpus has no object
  `in` case). Only a string member can match: mbel map keys are strings, and
  the checked entry rejects a non-string member outright, so coercing numbers
  to keys would invent matches the checker forbids. This un-skips the
  transcribed upstream row 026 (`1 in [1, 2, 3] && "foo" in {foo: 0, bar: 1}
  && "Bar" in Foo`): the want table is now 151 transcribed + 16 documented
  skips.
- **The `matches` pattern cache is now capacity-bounded.** It grew for the
  lifetime of an engine: every distinct pattern and its compiled program
  were retained forever, and the lookup is a linear scan, so both memory and
  per-match time degraded with the number of distinct patterns seen.
  Successful patterns are capped at 256 (`regex_cache_capacity()`),
  remembered failures at 64 (`regex_failed_capacity()`); when full, the
  oldest half is dropped so inserts stay amortized O(1).
- **`sort` returned integer arrays unsorted in the standard dialect.**
  `sort_values` classified values by matching `NumVal` and `StrVal`, so the
  `IntVal` elements the standard dialect produces for integer literals and
  integer arithmetic fell through to the "mixed array, no total order"
  branch and came back in input order — silently, with no error
  (`sort([3,1,2])` → `[3,1,2]`). `IntVal` now counts as numeric, and two
  `IntVal`s compare as exact int64 so ordering above 2^53 is not lost
  through the double fallback. Floats, strings and mixed numeric arrays are
  unchanged.
- **`get` ignored integer indices in the standard dialect.** Its array
  branch matched `@ast.NumVal(d)` only, so `get([3,1,2], 1)` returned the
  fallback (`nil`) instead of the element. Both integer kinds are handled
  now; out-of-range and negative indices still fall back.

  `sort`, `get` and the membership equality were all invisible to the
  existing tests because the only coverage drove those builtins through the
  **legacy** dialect, whose lexer produces nothing but `NumVal`.
  `engine_test/typed_builtin_test.mbt` exercises them through `eval_expr` on
  both engines with explicit value kinds, and AGENTS.md records the rule.


## [0.3.5] — 2026-10-14

### Fixed

- **`matches` now implements RE2 regex semantics.** `grammar_regex_match`
  called `@string.Regex::string`, which builds a *literal* matcher — the
  pattern was matched as plain text — so `matches` behaved like
  `contains` (`"hello" matches "^h.*o$"` was `false`). It now compiles a
  real pattern through the core parser, and a malformed pattern raises
  instead of silently returning `false`. That error path already existed
  in the code but was unreachable, which is why this reads as a
  wrong-constructor bug rather than a deliberate cut.
- **Pattern errors carry the engine's own diagnostic.** The failure path
  discarded it and reported a bare `invalid regex: <pattern>`; the
  message now names the offending construct, and the failure text is
  cached so a repeated evaluation reports exactly the same message on
  both engines.

### Added

- **RE2 → core translation layer** (`evaluator/regex_translate.mbt`), so
  the RE2 constructs with a core equivalent behave as in Go: class
  shorthands (`\d \D \w \W`, and `\s \S` translated to `[\t\n\f\r ]` —
  Go's `\s` excludes `\v` while core's `[[:space:]]` includes it), `.`
  (any character except newline; `(?s)` for dot-all), a leading or
  trailing `-`/`]` in a character class, bare `(?i)`/`(?s)` flags, and
  named groups.
- **Go differential harness for `matches`**: `tools/regex_corpus.txt`
  (106 cases), `tools/regex_oracle.go` (Go's `regexp`, i.e. RE2 — the
  engine expr itself uses), `tools/gen_regex_mbt.py` (freezes the
  verdicts) and `engine_test/regex_re2_test.mbt` (asserts mbel agrees on
  every row, on Walk and Vm). 106/106 identical.

### Changed

- The documentation claim that the MoonBit core regex is "literal-only"
  was wrong, and so was "the remaining gaps are `\d`/`.`/`(?i)`" — those
  are now translated. `docs/en/language-definition.md`,
  `docs/zh/language-definition.md`, `docs/expr-gap-analysis.md`,
  `docs/coverage-vs-expr.md`, `docs/review-roadmap-2026-09-06.md`,
  `tools/README.md` and the README state the supported surface and the
  exact cuts.
- TestExpr want-table rows 033/034 — the two rows skipped as a "regex
  cut" — are now transcribed and asserted on both engines (150
  transcribed + 17 documented skips). `builtin_test` gains real-regex
  cases plus an invalid-pattern case, and the VM parity suite asserts
  regex values and the invalid-pattern error message agree across
  engines.
- **API:** `@evaluator.Grammar`'s `regex_failed` cache field changed type
  from `Array[String]` to `Array[(String, String)]` — pattern plus the
  message to re-raise — so a failed pattern keeps one consistent error
  text. `Grammar` is `pub(all)`, so this is a source-level change for code
  that builds a grammar literal; `default_grammar()` and the engine entry
  points are unaffected.

### Documented cuts

`matches` rejects, with an actionable `invalid regex: …` message rather
than a silent wrong answer: `\p{…}`/`\P{…}` Unicode properties, `(?m)`
multiline, `\D`/`\W`/`\S` inside a character class, `\Q…\E`, `\xHH`,
`(?P<name>…)`, `(?U)`, and switching `(?i)` back off inside an active
`(?i)` scope.

## [0.3.4] — 2026-10-11

### Added

- `THIRD_PARTY_NOTICES.md`: the MIT copyright and full license text for
  the expr-lang/expr test fixtures transcribed into
  `expr_test/want_table_test.mbt` and `expr_test/checker_ok_test.mbt`,
  with the covered scope and the exact upstream revision
  (`4b31df3`, tag v1.17.8 plus eight commits). Both files now declare
  `SPDX-License-Identifier: Apache-2.0 AND MIT` and point at the notice;
  the surrounding MoonBit harness remains Apache-2.0. The root file is
  included in the `moon package` source package.

### Changed

- `docs/coverage-vs-expr.md` §6.3 records the transcription provenance;
  the earlier "v1.17.8, 167 rows" note conflated the tag (163 TestExpr
  rows) with the transcribed revision.
- Generated repo-local diagrams (`architecture.html`,
  `architecture-dialect-engine.html`) are gitignored so they stay out of
  the published source package.

## [0.3.3] — 2026-09-10

Documentation patch: the user-facing docs are synced to the 0.3.2
feature set (no code changes; the mooncakes package page picks up the
current README with this release).

### Changed

- `docs/{zh,en}/functions.md`: the expression-defined-function page now
  describes the 256-level instance-wide recursion cap (the
  "bounded only by the host stack" note predated the hardening) and
  calls the playground UI a drawer, matching the shipped page.
- `README`: the playground section lists `eval_with_functions(code,
  env, funcs_json, mode, engine)` and `describe_functions(funcs_json)`
  with their signatures, mentions the custom-functions drawer, and
  documents the stateless-wasm persistence contract for embedders.
- `docs/{zh,en}/language-definition.md`: the errors/budgets section
  adds the 0.3.2 resource guards (source-length cap, user-function
  recursion 256, deep nesting 1024, range ≤ 1e6 elements, repeat output
  ≤ 1e6 chars) and links the full table in "Security model".

## [0.3.2] — 2026-09-09

Custom user-function extension (expression-defined functions, JSON
function files, playground drawer UI) plus the security hardening pass
(resource-exhaustion guards from the sandbox assessment).

### Added

- **Expression-defined user functions**: register functions whose body
  is an expression source string — `Engine::add_expression_functions(defs,
  defaults)` (both pools, so `f(x)`, standard pipes and classic pipes
  all resolve), standalone `user_function_params(name, body)`, and the
  `UserFunctionDef { name, params?, body }` shape. `params` may be
  omitted: free identifiers are auto-extracted from the (compiled,
  folded) body in first-appearance order. `defaults` (typically the
  evaluation env) provides fallback bindings for unpassed parameters;
  explicit arguments win. Names are validated atomically (identifiers,
  not keywords/aggregates/`$env`, unique); ordinary builtins may be
  overridden via upsert. Vm bytecode is cached per function; recursion
  is capped by an instance-wide depth counter (see Security).
- **Playground custom functions**: a 🧩 drawer (right-side popup, opened
  from the control row) loads a functions file (format v1:
  `{version, functions:[{name, params?, body, description?}], env?}`)
  via file picker or a pretty-printed editor, renders resolved
  signatures as chips and persists in localStorage (restored on
  reload); the file's `env` example fills the environment box. New wasm
  exports `eval_with_functions(code, env, funcs_json, mode, engine)`
  (mode ∈ eval/checked/legacy; env doubles as the functions' default
  bindings) and `describe_functions(funcs_json)`. Layout regrouped:
  dialect/engine selectors and buttons span one row above the
  expression; the env JSON is a large pretty-printed textarea; quick
  examples and the advanced view stack under the result card. Example
  file `playground/functions.example.json`.
- Engine-level userfunc suites on both engines: calls, pipes,
  strict-mode whitelist, env fallback, recursion, mutual references and
  validation error paths.

### Security (resource-exhaustion hardening)

- **User-function recursion cap**: expression-defined functions are
  bounded by an instance-wide 256-level call-depth counter (direct,
  mutual, and cross-batch recursion), raising
  `function call depth exceeded (more than 256 levels)` instead of
  overflowing the host stack.
- **Range span computed in Int64**: `(-2147483648)..2147483647` used to
  wrap the 32-bit `hi - lo` check and attempt a ~2^32-push materialization;
  the 1e6-element cap now holds for extreme bounds too.
- **Source-length cap**: both dialect entries reject input longer than
  max_nodes × 16 characters before tokenizing (a single huge string
  literal is one token, so node budgets could not bound lexer memory).
- **repeat output cap**: the output size (len × count) is capped at 1e6
  characters, closing the `repeat(long, 1e6)` amplification.
- **Deep-nesting guards**: structural equality (`==`/`!=`/`in`),
  `toJSON` and flatten reject or truncate values nested deeper than
  1024 levels (`value nesting too deep (more than 1024 levels)`); the
  flatten guard moved below the smallest host stack; array
  stringification truncates with "…" instead of recursing off the
  stack. Core-json's own 1024 parser depth already bounds `fromJSON`.
- **Playground**: the one dynamic `innerHTML` (WASM load error message)
  now renders via textContent nodes.
- Test suite grown to 235 tests × 3 targets; every guard is asserted on
  both engines and all three targets (native/wasm-gc/js).

## [0.3.1] — 2026-09-07

Stage-4 close-out patch: the remaining 4.4 items landed, together with
playground tooling and de-originated user-facing naming.

### Added
- **Byte strings evaluate as `BytesVal`** (4.4.3 close-out, expr
  `[]byte` parity): `b"…"`/`B'…'` values now evaluate instead of
  raising; typed comparison/`type()`/`toJSON` cover bytes.
- **Position-carrying Compile-mode errors** (4.4.4 close-out): checker
  errors carry expr's FileError layout — `msg (L:C)` plus the source
  line and a caret column.
- **Official test-table transcription** (4.4 gate acceptance): expr's
  TestExpr and checker TestCheck suites transcribed into the safety
  net (want-table harness in expr_test).
- **Playground execution-engine selector**: `eval_expr`/`eval_jexl`/
  `eval_checked` exports take an `engine` argument (`"walk"`/`"vm"`),
  so every dialect/mode runs on the walk-tree interpreter or the
  bytecode VM; quick examples grown to 18 (incl. a multi-line
  let + if/else + `all()` demo); elapsed time reported in µs.
- Options audit (4.4.5 close-out): env-whitelist/AsBool alignment
  decisions recorded (docs/coverage-vs-expr.md §6.2 item 8).

### Fixed
- Playground timing read 0 or 1 000 000 ns on hosts whose
  `performance.now()` is coarsened to 1 ms — single-shot measurement
  replaced by an amplified ~40 ms window average, then displayed in
  µs (auto-switching to ms for heavy expressions).

### Changed
- User-facing terminology de-originated: **standard dialect** (Eval /
  Compile modes) and **classic dialect (legacy)** replace the
  porting-source names in the playground, README, and the en/zh user
  manuals (one reference-baseline note per docs set); README roadmap
  refreshed to the 4.4 close-out list. API identifiers
  (`Engine::eval_expr` etc.) are unchanged.
- Test suite grown to 215 tests × 3 targets (native/wasm-gc/js).

## [0.3.0] — 2026-09-07


Stage-4 typed milestone: typed value model, static checker with a
strict Compile-mode entry, and a locked three-dialect API; the expr
front end now matches expr-lang (v1.17.8) semantics on typed
operations, and a browser playground ships with the module.

### Added
- **Typed value model (4.4.3)**: `IntVal(Int64)` values — expr integer
  literals lower to `IntVal` (out-of-int64 is a parse error); shared
  operators follow expr runtime typing (int-preserving `+ - *` with Go
  wraparound, int/float widening, `/` always float without division-by-
  zero errors, `%` integer-only with "integer divide by zero", unary
  minus type-preserving, cross-type `==` false and ordering/mixed `+`
  raise "invalid operation"); typed builtin/aggregate returns
  (`len`/`count`/`int()`/`sum` etc.), exact `toJSON` (int64 full
  precision, NaN/Inf → null).
- **Static checker + strict entry (4.4.4)**: `Engine::eval_expr_checked`
  (Compile mode) — Nature inference, operator type rules, let-binding
  scoping, homogeneous container elements, core builtin argument
  checks, and a strict env whitelist ("unknown name x"); Eval mode
  stays dynamic (typed runtime errors only).
- **Dialect/mode API locked (4.4.5 surface)**: three documented
  entries — `Engine::eval` (Jexl legacy, JS semantics, corpus-locked),
  `Engine::eval_expr` (expr Eval mode), `Engine::eval_expr_checked`
  (expr Compile mode) — all running on Walk and Vm under the same
  budgets (docs/coverage-vs-expr.md §5, README "Dialects and
  evaluation modes").
- **Program disassembler (4.3)**: `evaluator.disassemble` prints every
  VM instruction with decoded constants and jump targets.
- **Browser playground (`playground/`)**: test page with a wasm-gc
  entry package exporting `eval_expr`/`eval_jexl`/`eval_checked`/
  `disassemble`/`dump_ast` (js-string builtins string interop, no glue
  code); three dialect modes labeled (expr recommended, jexl legacy),
  real AST/bytecode/debug views.
- **English + Chinese user docs**: getting-started, language
  definition, functions, visitor, patch; docs/ coverage matrix and gap
  analysis updated.

### Fixed
- Expr front end (verified against expr-lang v1.17.8): pipes into
  predicate aggregates parse their first explicit argument in predicate
  context (`tweets | filter(.Content contains "Hello") | map(.User) |
  first()`); Jexl bracket predicates `items[.price <= 2]` accepted as a
  documented compatibility extension (lowered to the legacy relative
  FilterExpression on both engines); pointers `#`/`#index`/`#acc` are
  predicate-only (parse error elsewhere); a pipe's right side must be a
  parenthesized call, matching expr.
- Vm relative-filter loop now maintains the typed pointer slots
  (`#`/`#index`) like the Walk per-element evaluator — element filters
  ran on Walk but read nil slots on Vm; `#index` is the real position on
  both engines.
- Playground engine instances register the CLI demo transforms
  (dbl/first/concatWith) so the legacy `|` pipe behaves like the docs
  and the corpus driver.

### Changed
- Test suite grown to 207 tests × 3 targets (native/wasm-gc/js), each
  expr case asserting Walk/Vm parity.
- Remaining stage-4 items tracked in docs/coverage-vs-expr.md §6.2:
  byte-string evaluation, position-carrying checker errors, legacy
  package physical split, Options alignment (env whitelist/AsBool),
  and the expr TestExpr 167-line want-table transcription (4.4 gate).

## [0.2.0] — 2026-09-06

Stage-4 expr catch-up: syntax layer complete, both engines genuinely
parity-tested.

### Added
- **expr front-end package (`expr/`)**: expr-lang (v1.17.8) dialect
  lexer + Pratt parser + lower bridge to the legacy AST — full literal
  family (hex/oct/bin/underscores/exponents/`.5`, raw backtick and
  byte strings, expr escape set incl. `\u{…}`/octal), comments,
  keyword operators (`in`/`matches`/`contains`/`startsWith`/
  `endsWith` + `not`-suffix forms), chained comparisons, `??` mixing
  guard, `**`/`^` right-assoc power with unary precedence parity
  (`-2**2 = -(2**2)`), `?.`/`?.[`, slices, if/else blocks, `let` +
  `;` sequences, `{…}` predicates with `#`/`#index`/`#acc`, `$env`,
  pipes.
- **Evaluation of the new syntax on both engines**: lexical scope
  (locals in the walk evaluator; VM `OP_SLICE`/`OP_LOADLOCAL`/
  `OP_ADDLOCAL`/`OP_POPLOCAL`/`OP_ENV`, now 26 opcodes), slice
  semantics, `$env` = root context, unary minus, nil-safe string
  operators, `Engine::eval_expr`/`eval_ast` API.
- **Safety-budget parity**: the Vm engine enforces the `max_depth`
  eval-depth budget (per-instruction source-AST depths); the expr
  front-end parse applies `max_nodes` and recursion/depth guards.
- Real dual-engine performance & stability measurements
  (docs/coverage-vs-expr.md §7) and version-management rules
  (AGENTS.md).

### Fixed
- Vm engine never dispatched end-to-end since its introduction —
  restored, exposing and fixing genuine dispatch bugs (missing
  `OP_LOADSLOT` arm, eager `&&`/`||`/`??` operand compilation, elvis
  result loss, `OP_FILTERBEGIN/END` pc semantics, missing-branch
  runtime raise via `CRaise`). Early "Vm" measurements (perf report,
  README tables) were tree-walk data and are marked invalid.
- Byte-string lexing (`b"…"` mis-lexed as an identifier), escape
  validation, `#age`-style unknown pointers now compile errors.

### Changed
- 15 predicate aggregates (map/filter/count/reduce/…) with typed slots
  on both engines; `{}` predicate blocks accepted.
- Test suite grown to 188 tests × 3 targets (native/wasm-gc/js).

## [0.1.0] — 2026-09-05

Initial release candidate: full Jexl port with the dual-engine
bytecode VM, safety budgets, builtin library, and JSON-context CLI.

### Added
- Jexl-compatible dynamic evaluation (tree-walk reference engine),
  3,360+ expression differential corpus against real Jexl.
- Bytecode VM as a second engine (Walk/Vm switchable), constant
  folding, parallel-array instruction encoding, native filter loops.
- Safety budgets (node/nesting limits, eval depth, shared step
  budget), expr-style builtins (57/64 coverage), `matches`/`..`/`??`
  operators, predicate aggregates with `#`/`#index`/`#acc` slots.
- CLI expression runner with JSON contexts; module renamed to
  `dimon-83/mbel` (`engine` package).
