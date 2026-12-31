# Proposal: converge on the bytecode Vm and retire the Walk engine

- **Status:** Accepted — implementation pending
- **Date:** 2026-12-28
- **Target:** 0.6.0
- **Author:** mbel maintainers
- **Related:** `docs/coverage-vs-expr.md` §7, `evaluator/vm.mbt`,
  `evaluator/evaluator.mbt`, `engine/engine.mbt`, `engine/exprapi.mbt`,
  `engine/expression.mbt`, `playground/web/web.mbt`,
  `engine_test/vm_parity_test.mbt`, `engine_test/budget_parity_test.mbt`

## TL;DR

mbel currently ships two execution engines for the same AST and the same
semantic layer: the reference tree-walk interpreter (`Walk`) and the
bytecode stack machine (`Vm`). Both are exposed through
`EngineMode` / `Engine::set_engine`, and both must satisfy a permanent
parity contract.

**Decision: keep `Vm`, retire `Walk`.** The two engines add no language
expressiveness (they share `semantics.mbt`, aggregates, regex translation
and the value model), while `Vm` is the engine that wins on the workload
profile mbel targets — predicate filters, aggregates and long expression
chains — and the engine the downstream consumer already selects. `Walk`
survives only as a temporary internal test oracle during migration.

This is not a claim that `Vm` is faster on every input. Measured in
[`coverage-vs-expr.md`](../coverage-vs-expr.md) §7:

| Workload (100 items / precompiled) | Walk | Vm | Vm delta |
| --- | ---: | ---: | ---: |
| long-predicate filter, native | 24.6 µs | 7.60 µs | **−69%** |
| long-predicate filter, wasm-gc | 16.3 µs | 10.0 µs | **−39%** |
| short-predicate filter, native | 5.50 µs | 3.10 µs | **−44%** |
| aggregate `filter+sum`, native | 7.02 µs | 4.17 µs | **−41%** |
| 50-term chain, native | 1.35 µs | 615 ns | **−55%** |
| constant evaluation, native | 22.9 ns | 50.0 ns | +118% |
| string builtin chain, js | 410 ns | 441 ns | +7.5% |
| end-to-end parse+fold+codegen, js | 5.45 µs | 7.05 µs | +29% |

`Walk`'s remaining wins are micro/cold workloads and avoidable when
programs are cached (see Phase 2). The dual-engine cost is not only code
size: both engines have to be exercised by parity tests forever, and a
dispatch regression can make the parity suite pass without ever running
the second engine. That happened once already (VM dispatch was missing
from the end-to-end path until `f37f10d`; the earlier parity run was a
false green).

## Goals and non-goals

**Goals**

1. One supported runtime (`Vm`) with one definition of observable
   behavior: values, error messages, budgets and resource accounting.
2. Keep the Vm's hot-path wins for filters, aggregates and long chains
   while removing per-call compile cost from the common evaluation APIs.
3. Delete the second runtime, its parity matrix and its documentation
   caveats; keep a single-engine golden corpus as the semantic oracle.
4. Preserve the public embedding contract for one minor release
   (`EngineMode`, `set_engine`, the wasm `engine` argument) through
   compatibility aliases.

**Non-goals**

- No language-surface changes and no new builtins in this migration.
- No version bump/tag/publish in the implementation commits; the
  release checklist handles those separately.
- No requirement to reconstruct `Walk` as a long-lived debug mode.

## Memory and compatibility notes

- `Walk` keeps only the AST per compiled `Expression`; each evaluation
  allocates an `Evaluator` and relative filters allocate evaluators per
  element. `Vm` keeps the AST plus a `Program` (parallel `Int32` arrays
  for opcodes/operands/depths, constants, `max_stack`) and allocates a
  pre-sized stack per run. The bytecode is compact and removes per-element
  evaluator allocation on hot filters; the persistent cost per cached
  expression is the bytecode. Once `Walk` is gone, drop AST retention
  after a successful compile when diagnostics do not need it.
- `Engine::eval_expr`/`Engine::eval_ast` currently compile bytecode **per
  call**; only `Expression` caches `program`. A Vm-only engine must add a
  bounded program cache to those entry points (or make the compiled
  `Expression` path the explicitly documented hot path) before switching
  the default, otherwise repeated one-off evaluation pays codegen every
  time (up to +29% end-to-end on js).
- `Engine::add_binary_op_manual` stores on-demand operators. The Vm's
  `OP_LAZYBIN` currently calls back into the tree-walk `Evaluator`
  (`VmState::walk_eval`). `Walk` cannot be deleted until on-demand
  operators are executed natively by the Vm (or the callback entry is
  redesigned); this is Phase 1.
- The playground/wasm ABI accepts `"walk"` or `"vm"` in the `engine`
  argument. The ABI manifest and parity fixture use both. After
  retirement, `"walk"` must remain an accepted alias (documented
  deprecation) or be rejected only with an ABI-version decision; do not
  silently change the calling convention.

## Phased plan

Each phase is independently reviewable and leaves the tree green on
native, wasm-gc and js. Phases 0–2 are non-breaking internal work; Phase
3 flips defaults; Phase 4 is the breaking cleanup.

### Phase 0 — lock the baseline (no behavior change)

- [ ] Extend `engine_test/bench_test.mbt` with a stable pairing:
  compiled `Expression` vs `Engine::eval_expr` for (a) a single-record
  arithmetic/string expression and (b) a 100-item filter/aggregate.
  Record the numbers in `docs/coverage-vs-expr.md` §7 with the existing
  method (10×N, three targets).
- [ ] Add a small allocation/memory check for a long-lived compiled
  `Expression` on each engine (program retained vs AST-only), using the
  existing test harness conventions; keep it diagnostic, not a hard
  platform-specific byte count.
- [ ] Define the acceptance thresholds in this proposal: no regression
  beyond noise (σ) on Vm filter/aggregate/chain benchmarks; any
  micro-workload regression accepted only if the program cache recovers
  the compile cost and the absolute delta stays below the documented
  budget.

**Exit:** benchmark + memory baseline recorded; no production behavior
changed.

### Phase 1 — make the Vm self-contained

- [ ] Implement on-demand / lazy operator bytecode natively in
  `evaluator/vm.mbt` so `add_binary_op_manual` no longer depends on
  `VmState::walk_eval`; remove `walk_eval` once no node needs it.
- [ ] Audit every `OP_LAZYBIN` emission and every `CAst` constant use;
  replace with compiled sub-programs or a narrow callback that carries
  its own budget/context without constructing a tree `Evaluator`.
- [ ] Add Vm-only coverage for custom binary/unary operators, manual
  evaluation, filters inside predicates, `let`/sequence locals, slices
  and env whitelisting (the existing `vm_parity` cases are the seed;
  run each case directly on Vm).
- [ ] Keep `Walk` dispatch untouched in this phase so parity remains
  available as the oracle.

**Exit:** VM can evaluate every AST node and operator supported by the
public API without calling the tree-walk evaluator; full suite green on
three targets.

### Phase 2 — bounded compile caching and the hot-path API

- [x] Support the standard dialect on the compiled-`Expression` hot path:
  `Engine::compile_expr(source)` (Eval mode) and
  `Engine::compile_expr_checked(source, ctx)` (Compile mode plus strict
  names) parse/lower/fold once and return a reusable `Expression`; Vm
  reuses the cached program across `eval` calls, and `Expression::compile`
  rebuilds in the same dialect. (2026-12-31; documented in README
  "Dialects and evaluation modes".)
- [ ] Add a bounded, grammar-aware program cache for
  `Engine::eval_expr` / `Engine::eval_ast` (keyed by source text plus a
  registry/grammar generation counter; invalidate on
  `add_*`/`remove_op`/user-function registration/changed limits that
  affect compilation). Bound it like the regex cache and expose a clear
  method (`clear_caches` should cover it). **Not implemented yet (as of
  2026-12-31): string-based `eval_expr` / `eval_ast` still compile
  bytecode per call; only a compiled `Expression` reuses its program.**
- [ ] Decide AST lifetime: after compiling a program, release the AST
  when it is not needed for error positions or introspection; measure
  long-lived `Expression` memory before/after.
- [x] Document that `Expression::compile` + repeated `eval` is the
  zero-recompile hot path. (For classic expressions this is
  `Expression::compile`; the standard-dialect constructors
  `compile_expr` / `compile_expr_checked` are documented in README
  "Dialects and evaluation modes", 2026-12-31.) The bounded program cache
  for string-based `eval_expr` / `eval_ast` callers described above is
  **not implemented yet**; when added, it will be only a bounded
  convenience, not the documented hot path.
- [ ] Re-run the Phase 0 benchmarks; verify Vm end-to-end numbers
  improve and heavy-workload wins are unchanged or better.

**Exit:** repeated `eval_expr` of the same source does not recompile;
cache memory is bounded and invalidates correctly; three-target tests
and benchmarks green.

### Phase 3 — switch the default to Vm (compatibility window)

- [ ] Change `Engine::new()` default from `Walk` to `Vm`; make the CLI
  and playground default to `vm` (keep accepting explicit `"walk"` and
  `"vm"` in the wasm ABI).
- [ ] Keep `EngineMode` and `Engine::set_engine` compiling: document
  them as deprecated; `Walk` is accepted and mapped to the Vm for one
  minor release (or kept as an internal test-only switch). Emit
  deprecation notes in README/CHANGELOG, not a hard error.
- [ ] Remove Walk from the wasm fixture generation default where
  appropriate, but keep the existing `"walk"` ABI cases asserting the
  alias behavior so the fixture stays green.
- [ ] Update `README`, `AGENTS.md` (tooling/testing notes if needed),
  `docs/en`/`docs/zh` wasm-embedding docs, and the language docs that
  claim a default engine.
- [ ] Run the full three-target matrix plus the stability/parity suite
  with the default flip, then run the memory check again.

**Exit:** default users run Vm; downstream calls such as
`set_engine(@engine.Vm)` still compile and run; `"walk"` ABI calls remain
well-defined; no benchmark regression beyond the accepted thresholds.

### Phase 4 — remove Walk

- [ ] Delete the tree-walk dispatch in `evaluator/evaluator.mbt`
  (keeping the shared semantic helpers, `Grammar`, pool lookup, budget
  cell and `EvalError`); delete `evaluator/vm.mbt`'s remaining walker
  references if any.
- [ ] Remove `EngineMode`/`set_engine` or reduce them to documented
  no-op compatibility shims for one release; remove `Evaluator`'s public
  constructor entry points from the generated interface if they are no
  longer part of the API (review the `.mbti` diff).
- [ ] Replace `engine_test/vm_parity_test.mbt` /
  `budget_parity_test.mbt` dual-mode loops with single-engine tests
  plus the golden corpus; keep error-message and NaN-aware assertions.
- [ ] Remove parity-only helpers from `stability_test.mbt` and
  `expression` docs; update `docs/coverage-vs-expr.md` to describe one
  engine and remove stale Walk/VM comparison prose.
- [ ] Delete any now-unused Walk code (`rel_context` etc. only if the
  Vm no longer needs it); verify benchmarks, `.mbti`, formatting and
  three-target tests.

**Exit:** `Walk` no longer exists as a runtime path; the repository has
one engine, one test oracle and no dual-engine caveats. This phase is a
0.6.0 change (minor because pre-1.0) and lands only after Phases 0–3
are green.

### Phase 5 — post-migration cleanup

- [ ] Re-run the full benchmark matrix and record final Vm-only
  numbers; remove obsolete dual-engine commentary from docs.
- [ ] Ensure release/ABI checklist items (manifest, wasm artifacts,
  Rust fixture) are updated in the release commit, not here.
- [ ] If a regression appears after Phase 4, the rollback is the Phase 4
  commit only; Phases 0–3 remain independently revertible.

## Verification gates

Every phase:

- `moon test --target native`, `--target wasm-gc`, `--target js` green.
- `moon info && moon fmt` (pinned `.moonbit-version`) leaves only
  expected `.mbti` and formatting diffs.
- Budget/error-message tests and the golden corpus unchanged (or
  intentionally updated with a note).
- Benchmarks recorded for the affected paths before/after; treat
  differences within σ as noise.

## Risks and mitigations

| Risk | Mitigation |
| --- | --- |
| Vm is slower on tiny/one-shot expressions | bounded compile cache + `Expression` hot-path docs; Phase 0/2 thresholds |
| Bytecode cache grows memory | capacity bound + grammar-generation invalidation + `clear_caches`; measure |
| Manual-eval custom operators break | Phase 1 native lazy bytecode + Vm-only tests before any deletion |
| Downstream uses `set_engine(Walk)` or wasm `"walk"` | compatibility alias through one minor release; documented ABI policy |
| Behavior drift during refactor | keep Walk as oracle through Phase 3; golden corpus replaces parity only in Phase 4 |
| Hidden dispatch/parity false green | in Phase 1 add direct Vm tests; in Phase 4 delete the parity matrix after single-engine oracle passes |
