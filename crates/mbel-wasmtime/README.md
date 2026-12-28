# mbel-wasmtime

Embed the [MBEL](https://github.com/dimon-83/mbel) expression engine in Rust
through its portable C-ABI wasm artifact. Runs in-process with
[wasmtime](https://wasmtime.dev); no JavaScript host, wasm-gc or js-string
builtins involved.

```toml
[dependencies]
mbel-wasmtime = { path = ".../mbel/crates/mbel-wasmtime" }
```

```rust
use mbel_wasmtime::{EngineKind, Mbel};

let mbel = Mbel::new()?;           // verify hash/manifest, compile once
let mut evaluator = mbel.evaluator()?; // one per worker/thread
let output = evaluator.eval_expr("1 + 2", "{}", EngineKind::Walk)?;
assert_eq!(output, "3");
```

The runnable downstream example is
[`tools/bindings/rust-wasmtime`](../../tools/bindings/rust-wasmtime).

## What the crate owns

- Embeds `wasm/mbel-cabi.wasm` and `wasm/mbel.abi.json` with `include_bytes!` /
  `include_str!`.
- Pins and checks the wasm SHA-256, crate version == manifest `engineVersion`,
  ABI version, and cross-checks the manifest compiled into the wasm
  (`describe_abi()`) against the embedded manifest.
- Compiles the wasmtime `Engine` / `Module` once in `Mbel`; that type is
  `Send + Sync`. Each `Evaluator` owns a fresh `Store`, instance and scratch
  region and is meant to stay on one worker/thread.
- Handles the C-ABI string rules internally: UTF-16 **code-unit** lengths
  (not Unicode `chars()`), input rewrite immediately before each call,
  immediate output copy, and scratch growth/relocation when a single call
  needs more than the reserved region. The wasmtime `Memory` handle is
  re-queried after grow; no linear-memory slices are cached.
- Keeps JSON inputs/outputs as raw strings. Successful results are returned
  verbatim, never re-serialized or routed through `f64`
  (`serde_json/arbitrary_precision` is enabled). Only the `$error` envelope
  is inspected.
- Maps MBEL errors to `Error::Mbel(MbelError { code, message, pos })`,
  wasmtime traps to `Error::Trap`, fuel exhaustion to `Error::Timeout`,
  host/instantiation failures to `Error::Wasm`, and malformed envelopes/JSON/
  UTF-16 or manifest drift to `Error::Protocol`.
- Bounds live sessions by the manifest's `sessionLimit` (16 today). When a
  new session is requested at the limit, the least-recently-used session is
  released first; explicit handles are returned as `SessionId`.
- Offers MBEL limits (`Limits` → `eval_with_limits` / `configure_session`)
  and a host-side hard timeout via wasmtime fuel (`Evaluator::set_fuel`).

## API sketch

```rust
let mbel = Mbel::new()?;
let mut ev = mbel.evaluator()?;

ev.eval_expr(expr, env_json, EngineKind::Walk)?;
ev.eval_checked(expr, env_json, EngineKind::Vm)?;
ev.eval_jexl(expr, env_json, EngineKind::Walk)?;
ev.eval_with_limits(expr, env_json, EngineKind::Walk, &Limits {
    max_steps: Some(10_000),
    ..Limits::default()
})?;
ev.eval_with_functions(code, env_json, funcs_json, Mode::Checked, EngineKind::Walk)?;
ev.describe_functions(funcs_json)?;
ev.describe_abi()?;
ev.abi_layout()?;
ev.dump_ast(source)?;            // plain-text success output
ev.disassemble(source, env_json)?; // plain-text success output

let session = ev.create_session(funcs_json, Mode::Checked, EngineKind::Walk, "")?;
ev.eval_session(&session, "fee(amount)", r#"{"amount":50}"#)?;
ev.describe_session(&session)?;
ev.configure_session(&session, &Limits { /* ... */ })?;
ev.release_session(&session)?;
```

`eval_session`, `describe_session`, `configure_session` and `release_session`
all reject a handle that was released or LRU-evicted with
`Error::UnknownSession` (the engine's own `HANDLE_UNKNOWN` also maps to
`Error::Mbel` if it ever surfaces).

### Limits vs hard timeout

- **MBEL limits** (`maxNodes` / `maxDepth` / `maxSteps` / `allowRaise`) are
  engine semantics and return `Error::Mbel` with
  `ErrorCode::RuntimeBudget` (or `LimitsInvalid`). They do not poison the
  evaluator. `configure_session` follows MBEL's non-monotonic "lowering
  only" rule (compiled default is the baseline); enforce monotonic tightening
  on the host if untrusted input can drive it.
- **wasmtime fuel** is a host-side hard bound. Call
  `evaluator.set_fuel(Some(units))` before evaluating; the budget is reset
  before every wasm call. Exhaustion returns `Error::Timeout` and poisons
  that evaluator (`Error::Poisoned` afterwards) — create a fresh one from
  `Mbel::evaluator()`. Fuel is deterministic instruction accounting, not
  wall-clock seconds; pick the unit budget for your workload.

### Diagnostics

`dump_ast` and `disassemble` return plain text on success, so they use the
crate's diagnostic decoder; an actual `$error` envelope still becomes
`Error::Mbel`. All other wrappers require JSON and report invalid output as
`Error::Protocol`.

### Envelope detection

MBEL marks failure with JSON objects carrying both `$error` and `$code`
strings. The crate treats such a top-level object as an error; a successful
expression that deliberately returns a map with those two reserved keys would
be indistinguishable over the C-ABI JSON protocol. Avoid returning those two
keys from user expressions.

## Versioning and updating the vendored artifact

The crate is tied to one MBEL release:

- `Cargo.toml` version = MBEL `engineVersion` = `moon.mod` version (currently
  `0.5.5`).
- `WASM_SHA256` in `src/lib.rs` pins `wasm/mbel-cabi.wasm`.
- `tests/embedding.rs` asserts both, and (in the repo checkout) that
  `wasm/mbel-cabi.wasm` and `wasm/mbel.abi.json` are byte-identical to
  `playground/mbel-cabi.wasm` and `playground/mbel.abi.json`.

When MBEL cuts a release:

1. `cp playground/mbel-cabi.wasm crates/mbel-wasmtime/wasm/mbel-cabi.wasm`
2. `cp playground/mbel.abi.json crates/mbel-wasmtime/wasm/mbel.abi.json`
3. Bump `crates/mbel-wasmtime/Cargo.toml` version and the `WASM_SHA256`
   constant (plus the literal in `tests/embedding.rs` / `engine_version`
   assertion as applicable) to the new engine version/hash.
4. `node tools/gen_rust_parity_cases.mjs` (JS-host parity fixture).
5. `cargo test --locked --manifest-path crates/mbel-wasmtime/Cargo.toml`.

Failures name the stale piece (hash, manifest, version or JS-host parity
case), so drift cannot pass silently.

## Tests and gates

```sh
# unit + integration + doc tests (includes 12k-call scratch-reuse check and
# per-lifecycle/session/LRU tests)
cargo test --locked --manifest-path crates/mbel-wasmtime/Cargo.toml

# JS-host parity fixture (Node >= 24, js-string wasm-gc)
node tools/gen_rust_parity_cases.mjs --check

# downstream consumer example
cargo run --release --locked --manifest-path tools/bindings/rust-wasmtime/Cargo.toml
```

The parity fixture has 31 cases generated from the **JS host** artifact
(`playground/mbel.wasm` under Node 24): both engines, typed values, emoji/BMP
strings, errors with positions, limits, function sets, introspection and
diagnostics. The Rust test replays them through the crate on the C-ABI
artifact and compares success strings byte-for-byte and error envelopes
field-for-field (`$error`, `$code`, `$pos`). Session lifecycle/eviction and
fuel/poison behavior are covered by Rust integration tests.

CI runs the same commands (see `.github/workflows/ci.yml`, `rust` job).
