// SPDX-License-Identifier: Apache-2.0

use std::path::Path;
use std::sync::OnceLock;

use mbel_wasmtime::{
    manifest_json, wasm_bytes, wasm_sha256, EngineKind, Error, ErrorCode, Limits, Mbel, Mode,
    Position, WASM_SHA256,
};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

fn mbel() -> &'static Mbel {
    static MBEL: OnceLock<Mbel> = OnceLock::new();
    MBEL.get_or_init(|| Mbel::new().expect("embedded MBEL wasm must initialize"))
}

fn evaluator() -> mbel_wasmtime::Evaluator {
    mbel().evaluator().expect("evaluator must instantiate")
}

fn engine(name: &str) -> EngineKind {
    match name {
        "walk" => EngineKind::Walk,
        "vm" => EngineKind::Vm,
        other => panic!("unknown engine {other}"),
    }
}

fn mode(name: &str) -> Mode {
    match name {
        "eval" => Mode::Eval,
        "checked" => Mode::Checked,
        "legacy" => Mode::Legacy,
        other => panic!("unknown mode {other}"),
    }
}

fn limits_from_json(text: &str) -> Limits {
    let value: Value = serde_json::from_str(text).expect("fixture limits JSON");
    Limits {
        max_nodes: value
            .get("maxNodes")
            .and_then(Value::as_u64)
            .map(|v| v as u32),
        max_depth: value
            .get("maxDepth")
            .and_then(Value::as_u64)
            .map(|v| v as u32),
        max_steps: value
            .get("maxSteps")
            .and_then(Value::as_u64)
            .map(|v| v as u32),
        allow_raise: value.get("allowRaise").and_then(Value::as_bool),
    }
}

const FEE_FUNCS: &str =
    r#"{"version":1,"functions":[{"name":"fee","params":["amount"],"body":"amount * 2 + 1"}]}"#;

#[test]
fn abi_version_hash_and_vendored_artifacts_are_locked() {
    let mbel = mbel();
    assert_eq!(mbel.abi_version(), 1);
    assert_eq!(mbel.engine_version(), env!("CARGO_PKG_VERSION"));
    assert_eq!(mbel.engine_version(), "0.6.1");
    assert_eq!(mbel.session_limit(), 16);

    let digest: String = Sha256::digest(wasm_bytes())
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect();
    assert_eq!(digest, WASM_SHA256);
    assert_eq!(wasm_sha256(), WASM_SHA256);
    assert_eq!(
        WASM_SHA256,
        "b832baa8cd14da27d9fca989fc0b86a5eadd53358325b4baad1130b212c942af"
    );

    let manifest: Value = serde_json::from_str(manifest_json()).expect("valid manifest JSON");
    assert_eq!(manifest["abiVersion"], 1);
    assert_eq!(manifest["engineVersion"], env!("CARGO_PKG_VERSION"));

    let mut evaluator = evaluator();
    let live_manifest: Value =
        serde_json::from_str(&evaluator.describe_abi().expect("describe_abi"))
            .expect("describe_abi returns JSON");
    assert_eq!(live_manifest, manifest);
    let layout: Value =
        serde_json::from_str(&evaluator.abi_layout().expect("abi_layout")).expect("layout JSON");
    assert_eq!(layout["stringEncoding"], "utf16le");
    assert_eq!(layout["lengthPrefix"], "u32");
    assert_eq!(layout["headerOffset"], -4);
    assert_eq!(layout["terminator"], 2);

    // In the repo checkout the vendored copies must be byte-identical to the
    // playground artifacts (a packaged crate skips this repo-only check).
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let playground_wasm = root.join("playground/mbel-cabi.wasm");
    if playground_wasm.exists() {
        assert_eq!(
            wasm_bytes(),
            std::fs::read(&playground_wasm)
                .expect("read playground wasm")
                .as_slice(),
            "crates/mbel-wasmtime/wasm/mbel-cabi.wasm is stale; copy playground/mbel-cabi.wasm"
        );
        assert_eq!(
            manifest_json(),
            std::fs::read_to_string(root.join("playground/mbel.abi.json"))
                .expect("read playground manifest"),
            "crates/mbel-wasmtime/wasm/mbel.abi.json is stale; copy playground/mbel.abi.json"
        );
    }
}

#[test]
fn stateless_evaluation_returns_raw_engine_json() {
    let mut evaluator = evaluator();
    assert_eq!(
        evaluator
            .eval_expr("1 + 2", "{}", EngineKind::Walk)
            .unwrap(),
        "3"
    );
    assert_eq!(
        evaluator.eval_expr("1 + 2", "{}", EngineKind::Vm).unwrap(),
        "3"
    );
    assert_eq!(
        evaluator
            .eval_expr("1 / 2", "{}", EngineKind::Walk)
            .unwrap(),
        "0.5"
    );
    assert_eq!(
        evaluator
            .eval_expr("type(1)", "{}", EngineKind::Walk)
            .unwrap(),
        "\"int\""
    );
    assert_eq!(
        evaluator
            .eval_expr("type(1.0)", "{}", EngineKind::Walk)
            .unwrap(),
        "\"float\""
    );
    assert_eq!(
        evaluator
            .eval_expr("\"a😀\"", "{}", EngineKind::Walk)
            .unwrap(),
        "\"a😀\""
    );
    assert_eq!(
        evaluator
            .eval_checked("1 + 2", "{}", EngineKind::Vm)
            .unwrap(),
        "3"
    );
    assert_eq!(
        evaluator
            .eval_jexl("1 + 2", "{}", EngineKind::Walk)
            .unwrap(),
        "3"
    );
    assert_eq!(
        evaluator
            .eval_expr("x", r#"{"x":{"a":1,"b":"z"}}"#, EngineKind::Walk)
            .unwrap(),
        r#"{"a":1,"b":"z"}"#
    );
}

#[test]
fn utf16_strings_handle_emoji_and_bmp_text() {
    let mut evaluator = evaluator();
    let env = r#"{"s":"a😀中"}"#;
    assert_eq!(
        evaluator
            .eval_expr(r#"s == "a😀中""#, env, EngineKind::Walk)
            .unwrap(),
        "true"
    );
    assert_eq!(
        evaluator.eval_expr("s", env, EngineKind::Walk).unwrap(),
        "\"a😀中\""
    );
    assert_eq!(
        evaluator
            .eval_expr("len(s)", r#"{"s":"a😀"}"#, EngineKind::Walk)
            .unwrap(),
        "2"
    );

    // Every argument must be rewritten with its true UTF-16 code-unit count;
    // a `chars().count()` header truncates surrogate pairs for non-BMP text.
    for i in 0..50 {
        let env = format!(r#"{{"s":"😀{i}中"}}"#);
        assert_eq!(
            evaluator.eval_expr("s", &env, EngineKind::Walk).unwrap(),
            format!("\"😀{i}中\"")
        );
    }
}

#[test]
fn large_input_relocates_scratch_and_grows_memory() {
    let mut evaluator = evaluator();
    let big = "x".repeat(300_000);
    let env = format!(r#"{{"s":"{big}"}}"#);
    // 300k bytes exceeds the initial 4-page scratch reservation.
    assert_eq!(
        evaluator
            .eval_expr("len(s)", &env, EngineKind::Walk)
            .unwrap(),
        "300000"
    );
    assert_eq!(
        evaluator
            .eval_expr("1 + 2", "{}", EngineKind::Walk)
            .unwrap(),
        "3"
    );
    assert_eq!(
        evaluator
            .eval_expr("len(s)", &env, EngineKind::Walk)
            .unwrap(),
        "300000"
    );
}

#[test]
fn mbel_errors_carry_code_message_and_position() {
    let mut evaluator = evaluator();

    match evaluator
        .eval_checked(r#"1 + "a""#, "{}", EngineKind::Walk)
        .unwrap_err()
    {
        Error::Mbel(m) => {
            assert_eq!(m.code, ErrorCode::CheckType);
            assert_eq!(m.pos, Some(Position { line: 1, col: 3 }));
            assert!(m.message.contains("mismatched types int and string"));
        }
        other => panic!("expected CHECK_TYPE envelope, got {other:?}"),
    }
    match evaluator
        .eval_expr("1 +", "{}", EngineKind::Walk)
        .unwrap_err()
    {
        Error::Mbel(m) => {
            assert_eq!(m.code, ErrorCode::ParseSyntax);
            assert_eq!(m.pos, Some(Position { line: 1, col: 4 }));
        }
        other => panic!("expected PARSE_SYNTAX envelope, got {other:?}"),
    }
    match evaluator
        .eval_expr("1", "{bad", EngineKind::Walk)
        .unwrap_err()
    {
        Error::Mbel(m) => {
            assert_eq!(m.code, ErrorCode::EnvJson);
            assert_eq!(m.pos, None);
        }
        other => panic!("expected ENV_JSON envelope, got {other:?}"),
    }
    match evaluator
        .eval_expr(r#"1 + "a""#, "{}", EngineKind::Walk)
        .unwrap_err()
    {
        Error::Mbel(m) => {
            assert_eq!(m.code, ErrorCode::RuntimeType);
            assert_eq!(m.pos, None);
        }
        other => panic!("expected RUNTIME_TYPE envelope, got {other:?}"),
    }
    match evaluator
        .eval_checked("x + 1", "{}", EngineKind::Walk)
        .unwrap_err()
    {
        Error::Mbel(m) => {
            assert_eq!(m.code, ErrorCode::CheckUnknownName);
            assert_eq!(m.pos, None);
        }
        other => panic!("expected CHECK_UNKNOWN_NAME envelope, got {other:?}"),
    }

    let displayed = evaluator
        .eval_checked(r#"1 + "a""#, "{}", EngineKind::Walk)
        .unwrap_err()
        .to_string();
    assert!(displayed.contains("CHECK_TYPE"));
    assert!(displayed.contains("1:3"));

    // MBEL semantic errors do not poison the evaluator.
    assert!(!evaluator.is_poisoned());
    assert_eq!(
        evaluator
            .eval_expr("2 + 2", "{}", EngineKind::Walk)
            .unwrap(),
        "4"
    );
}

#[test]
fn limits_and_session_configure_map_to_runtime_budget() {
    let mut evaluator = evaluator();
    let map_expr = "[1,2,3,4,5] | map(# * 2)";

    match evaluator
        .eval_with_limits(
            map_expr,
            "{}",
            EngineKind::Walk,
            &Limits {
                max_steps: Some(1),
                ..Limits::default()
            },
        )
        .unwrap_err()
    {
        Error::Mbel(m) => assert_eq!(m.code, ErrorCode::RuntimeBudget),
        other => panic!("expected RUNTIME_BUDGET, got {other:?}"),
    }
    match evaluator
        .eval_with_limits(
            "1 + 2",
            "{}",
            EngineKind::Walk,
            &Limits {
                max_nodes: Some(1),
                ..Limits::default()
            },
        )
        .unwrap_err()
    {
        Error::Mbel(m) => {
            assert_eq!(m.code, ErrorCode::ParseTooLarge);
            assert_eq!(m.pos, Some(Position { line: 1, col: 1 }));
        }
        other => panic!("expected PARSE_TOO_LARGE, got {other:?}"),
    }
    match evaluator
        .eval_with_limits(
            "1 + 2",
            "{}",
            EngineKind::Walk,
            &Limits {
                max_steps: Some(1_000_001),
                ..Limits::default()
            },
        )
        .unwrap_err()
    {
        Error::Mbel(m) => assert_eq!(m.code, ErrorCode::LimitsInvalid),
        other => panic!("expected LIMITS_INVALID, got {other:?}"),
    }
    assert_eq!(
        evaluator
            .eval_with_limits(
                "1 + 2",
                "{}",
                EngineKind::Walk,
                &Limits {
                    max_steps: Some(1_000_001),
                    allow_raise: Some(true),
                    ..Limits::default()
                },
            )
            .unwrap(),
        "3"
    );
    // MBEL budget errors leave the evaluator usable.
    assert!(!evaluator.is_poisoned());
    assert_eq!(
        evaluator
            .eval_expr("3 + 4", "{}", EngineKind::Walk)
            .unwrap(),
        "7"
    );

    let session = evaluator
        .create_session(FEE_FUNCS, Mode::Checked, EngineKind::Walk, "")
        .unwrap();
    let configured = evaluator
        .configure_session(
            &session,
            &Limits {
                max_steps: Some(1),
                ..Limits::default()
            },
        )
        .unwrap();
    let configured: Value = serde_json::from_str(&configured).unwrap();
    assert_eq!(configured["ok"], true);
    let described: Value =
        serde_json::from_str(&evaluator.describe_session(&session).unwrap()).unwrap();
    assert_eq!(described["limits"]["maxSteps"], 1);

    match evaluator
        .eval_session(&session, map_expr, "{}")
        .unwrap_err()
    {
        Error::Mbel(m) => assert_eq!(m.code, ErrorCode::RuntimeBudget),
        other => panic!("expected session RUNTIME_BUDGET, got {other:?}"),
    }
    evaluator
        .configure_session(
            &session,
            &Limits {
                max_steps: Some(1000),
                ..Limits::default()
            },
        )
        .unwrap();
    let described: Value =
        serde_json::from_str(&evaluator.describe_session(&session).unwrap()).unwrap();
    assert_eq!(described["limits"]["maxSteps"], 1000);
    assert_eq!(
        evaluator
            .eval_session(&session, "fee(amount)", r#"{"amount":50}"#)
            .unwrap(),
        "101"
    );
    evaluator.release_session(&session).unwrap();
}

#[test]
fn sessions_reuse_functions_and_lru_eviction() {
    let mut evaluator = evaluator();
    let session = evaluator
        .create_session(FEE_FUNCS, Mode::Checked, EngineKind::Walk, "")
        .unwrap();
    assert!(session.as_str().starts_with('s'));
    assert_eq!(evaluator.session_count(), 1);
    assert_eq!(
        evaluator
            .eval_session(&session, "fee(amount)", r#"{"amount":50}"#)
            .unwrap(),
        "101"
    );
    let described: Value =
        serde_json::from_str(&evaluator.describe_session(&session).unwrap()).unwrap();
    assert_eq!(described["handle"], session.as_str());
    assert_eq!(described["mode"], "checked");
    assert_eq!(described["engine"], "walk");

    evaluator.release_session(&session).unwrap();
    assert_eq!(evaluator.session_count(), 0);
    match evaluator
        .eval_session(&session, "fee(amount)", r#"{"amount":1}"#)
        .unwrap_err()
    {
        Error::UnknownSession(handle) => assert_eq!(handle, session.as_str()),
        other => panic!("expected UnknownSession, got {other:?}"),
    }
    assert!(matches!(
        evaluator.release_session(&session).unwrap_err(),
        Error::UnknownSession(_)
    ));

    // A rejected function set must not consume a session slot.
    let before = evaluator.session_count();
    match evaluator
        .create_session("{bad", Mode::Checked, EngineKind::Walk, "")
        .unwrap_err()
    {
        Error::Mbel(m) => assert_eq!(m.code, ErrorCode::FuncsJson),
        other => panic!("expected FUNCS_JSON, got {other:?}"),
    }
    assert_eq!(evaluator.session_count(), before);

    let limit = evaluator.session_limit();
    assert_eq!(limit, 16);
    let mut handles = Vec::new();
    for _ in 0..limit {
        handles.push(
            evaluator
                .create_session(FEE_FUNCS, Mode::Checked, EngineKind::Walk, "")
                .unwrap(),
        );
    }
    assert_eq!(evaluator.session_count(), limit);
    let first = handles[0].clone();
    let second = handles[1].clone();
    // Touching `first` makes `second` the least-recently-used session.
    assert_eq!(
        evaluator
            .eval_session(&first, "fee(amount)", r#"{"amount":1}"#)
            .unwrap(),
        "3"
    );
    let extra = evaluator
        .create_session(FEE_FUNCS, Mode::Checked, EngineKind::Walk, "")
        .unwrap();
    assert_eq!(evaluator.session_count(), limit);
    assert!(matches!(
        evaluator
            .eval_session(&second, "fee(amount)", r#"{"amount":1}"#)
            .unwrap_err(),
        Error::UnknownSession(_)
    ));
    assert_eq!(
        evaluator
            .eval_session(&first, "fee(amount)", r#"{"amount":1}"#)
            .unwrap(),
        "3"
    );
    assert_eq!(
        evaluator
            .eval_session(&extra, "fee(amount)", r#"{"amount":2}"#)
            .unwrap(),
        "5"
    );
    assert_eq!(
        evaluator
            .eval_session(&handles[limit - 1], "fee(amount)", r#"{"amount":3}"#)
            .unwrap(),
        "7"
    );

    evaluator.release_session(&extra).unwrap();
    assert_eq!(evaluator.session_count(), limit - 1);
}

#[test]
fn functions_statelessly_and_describe() {
    let mut evaluator = evaluator();
    let described: Value =
        serde_json::from_str(&evaluator.describe_functions(FEE_FUNCS).unwrap()).unwrap();
    assert_eq!(
        described,
        json!([{"name": "fee", "params": ["amount"], "description": ""}])
    );
    assert_eq!(
        evaluator
            .eval_with_functions(
                "fee(amount)",
                r#"{"amount":20}"#,
                FEE_FUNCS,
                Mode::Checked,
                EngineKind::Walk
            )
            .unwrap(),
        "41"
    );
    assert_eq!(
        evaluator
            .eval_with_functions("fee(21)", "{}", FEE_FUNCS, Mode::Eval, EngineKind::Vm)
            .unwrap(),
        "43"
    );
    match evaluator
        .eval_with_functions("nope(1)", "{}", FEE_FUNCS, Mode::Checked, EngineKind::Walk)
        .unwrap_err()
    {
        Error::Mbel(m) => assert_eq!(m.code, ErrorCode::CheckUnknownFunction),
        other => panic!("expected CHECK_UNKNOWN_FUNCTION, got {other:?}"),
    }
}

#[test]
fn fuel_timeout_poisons_only_that_evaluator() {
    let mut evaluator = evaluator();
    evaluator.set_fuel(Some(1));
    assert_eq!(evaluator.fuel(), Some(1));
    match evaluator
        .eval_expr("1 + 2", "{}", EngineKind::Walk)
        .unwrap_err()
    {
        Error::Timeout => {}
        other => panic!("expected Timeout, got {other:?}"),
    }
    assert!(evaluator.is_poisoned());
    assert!(matches!(
        evaluator
            .eval_expr("1 + 2", "{}", EngineKind::Walk)
            .unwrap_err(),
        Error::Poisoned
    ));

    // A fresh evaluator from the same shared Mbel is unaffected.
    let mut fresh = mbel().evaluator().unwrap();
    fresh.set_fuel(Some(10_000_000));
    assert_eq!(
        fresh.eval_expr("1 + 2", "{}", EngineKind::Walk).unwrap(),
        "3"
    );
    assert_eq!(
        fresh.eval_expr("2 + 3", "{}", EngineKind::Walk).unwrap(),
        "5"
    );
    assert!(!fresh.is_poisoned());
}

#[test]
fn long_lived_session_survives_scratch_reuse() {
    let mut evaluator = evaluator();
    let session = evaluator
        .create_session(FEE_FUNCS, Mode::Checked, EngineKind::Walk, "")
        .unwrap();
    for i in 0..12_000usize {
        let env = format!(r#"{{"amount":{i}}}"#);
        let output = evaluator
            .eval_session(&session, "fee(amount)", &env)
            .unwrap_or_else(|err| panic!("iteration {i} failed: {err}"));
        assert_eq!(output, (i * 2 + 1).to_string(), "iteration {i}");
    }
    let described = evaluator.describe_session(&session).unwrap();
    assert!(described.contains("fee"));
    assert_eq!(evaluator.session_count(), 1);
}

#[test]
fn mbel_is_shareable_across_worker_threads() {
    fn assert_send_sync<T: Send + Sync>() {}
    fn assert_send<T: Send>() {}
    assert_send_sync::<Mbel>();
    assert_send::<mbel_wasmtime::Evaluator>();

    let mbel = mbel();
    std::thread::scope(|scope| {
        let mut workers = Vec::new();
        for worker in 0..4usize {
            workers.push(scope.spawn(move || {
                let mut evaluator = mbel.evaluator().unwrap();
                for i in 0..50usize {
                    let expr = format!("{} + {}", worker + 1, i + 1);
                    let engine = if i % 2 == 0 {
                        EngineKind::Walk
                    } else {
                        EngineKind::Vm
                    };
                    assert_eq!(
                        evaluator.eval_expr(&expr, "{}", engine).unwrap(),
                        (worker + i + 2).to_string()
                    );
                }
            }));
        }
        for worker in workers {
            worker.join().unwrap();
        }
    });
}

#[test]
fn rust_crate_output_matches_js_host_fixture() {
    let fixture: Value =
        serde_json::from_str(include_str!("fixtures/parity.json")).expect("parity fixture JSON");
    assert_eq!(fixture["engineVersion"], env!("CARGO_PKG_VERSION"));
    let cases = fixture["cases"].as_array().expect("parity cases array");
    let mut evaluator = evaluator();
    let mut error_cases = 0usize;

    for case in cases {
        let id = case["id"].as_str().expect("case id");
        let function = case["function"].as_str().expect("case function");
        let args: Vec<&str> = case["args"]
            .as_array()
            .expect("case args")
            .iter()
            .map(|value| value.as_str().expect("string arg"))
            .collect();
        let expected = case["output"].as_str().expect("case output");

        let outcome: Result<String, Error> = match function {
            "eval_expr" => evaluator.eval_expr(args[0], args[1], engine(args[2])),
            "eval_checked" => evaluator.eval_checked(args[0], args[1], engine(args[2])),
            "eval_jexl" => evaluator.eval_jexl(args[0], args[1], engine(args[2])),
            "eval_with_limits" => evaluator.eval_with_limits(
                args[0],
                args[1],
                engine(args[2]),
                &limits_from_json(args[3]),
            ),
            "eval_with_functions" => evaluator.eval_with_functions(
                args[0],
                args[1],
                args[2],
                mode(args[3]),
                engine(args[4]),
            ),
            "describe_functions" => evaluator.describe_functions(args[0]),
            "describe_abi" => evaluator.describe_abi(),
            "abi_layout" => evaluator.abi_layout(),
            "dump_ast" => evaluator.dump_ast(args[0]),
            "disassemble" => evaluator.disassemble(args[0], args[1]),
            other => panic!("case {id}: unsupported fixture function {other}"),
        };

        let expected_error = serde_json::from_str::<Value>(expected)
            .ok()
            .and_then(|value| {
                let object = value.as_object()?;
                let message = object.get("$error")?.as_str()?;
                let code = object.get("$code")?.as_str()?;
                Some((
                    message.to_string(),
                    code.to_string(),
                    object.get("$pos").cloned(),
                ))
            });

        match outcome {
            Ok(actual) => {
                assert!(
                    expected_error.is_none(),
                    "case {id}: JS host returned error envelope {expected}, crate returned {actual}"
                );
                assert_eq!(
                    actual, expected,
                    "case {id}: raw output differs from JS host"
                );
            }
            Err(Error::Mbel(actual)) => {
                let (message, code, pos) = expected_error.unwrap_or_else(|| {
                    panic!("case {id}: crate returned {actual:?}, JS host returned {expected}")
                });
                error_cases += 1;
                assert_eq!(actual.code.as_wire(), code, "case {id}: $code differs");
                assert_eq!(actual.message, message, "case {id}: $error differs");
                match (&actual.pos, pos) {
                    (None, None) => {}
                    (Some(position), Some(pos)) => {
                        assert_eq!(
                            pos["line"].as_u64(),
                            Some(position.line as u64),
                            "case {id}: $pos.line differs"
                        );
                        assert_eq!(
                            pos["col"].as_u64(),
                            Some(position.col as u64),
                            "case {id}: $pos.col differs"
                        );
                    }
                    (actual_pos, expected_pos) => panic!(
                        "case {id}: $pos mismatch, crate {actual_pos:?} vs JS host {expected_pos:?}"
                    ),
                }
            }
            Err(other) => {
                panic!("case {id}: transport error {other:?}, JS host returned {expected}")
            }
        }
    }
    assert!(error_cases >= 5, "fixture should exercise error envelopes");
}
