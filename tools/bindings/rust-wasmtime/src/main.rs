// SPDX-License-Identifier: Apache-2.0

//! mbel Rust embedding example.
//!
//! Run from this directory:  cargo run --release
//!
//! This consumes the reusable `mbel-wasmtime` crate (../../../crates/mbel-wasmtime),
//! which embeds the C-ABI wasm artifact and wasmtime. The C-ABI contract is in
//! playground/mbel-cabi.md; the crate encapsulates its string/memory rules.

use mbel_wasmtime::{EngineKind, Error, Limits, Mbel, Mode};

fn main() -> Result<(), Error> {
    let mbel = Mbel::new()?;
    let mut evaluator = mbel.evaluator()?;

    // 1. introspection
    println!("string convention: {}", evaluator.abi_layout()?);
    println!(
        "mbel {} (ABI {})",
        mbel.engine_version(),
        mbel.abi_version()
    );

    // 2. stateless evaluation
    let sum = evaluator.eval_expr("1 + 2", "{}", EngineKind::Walk)?;
    println!("1 + 2 = {sum}");

    // 3. errors carry $code / $pos
    match evaluator.eval_checked(r#"1 + "a""#, "{}", EngineKind::Walk) {
        Ok(value) => println!("typed error: unexpected ok {value}"),
        Err(err) => println!("typed error: {err}"),
    }

    // 4. per-call limits
    match evaluator.eval_with_limits(
        "[1,2,3,4,5] | map(# * 2)",
        "{}",
        EngineKind::Walk,
        &Limits {
            max_steps: Some(1),
            ..Limits::default()
        },
    ) {
        Ok(value) => println!("limited eval: unexpected ok {value}"),
        Err(err) => println!("limited eval: {err}"),
    }

    // 5. sessions: register once, evaluate many times
    let funcs =
        r#"{"version":1,"functions":[{"name":"fee","params":["amount"],"body":"amount * 2 + 1"}]}"#;
    let session = evaluator.create_session(funcs, Mode::Checked, EngineKind::Walk, "")?;
    println!("session: {}", session);

    for amount in [20, 50, 80] {
        let env = format!(r#"{{"amount":{amount}}}"#);
        let output = evaluator.eval_session(&session, "fee(amount)", &env)?;
        println!("fee({amount}) = {output}");
    }

    // 6. budgets on a live session
    println!(
        "configure: {}",
        evaluator.configure_session(
            &session,
            &Limits {
                max_steps: Some(1000),
                ..Limits::default()
            }
        )?
    );

    evaluator.release_session(&session)?;
    println!(
        "after release: {}",
        evaluator
            .eval_session(&session, "fee(1)", r#"{"amount":1}"#)
            .unwrap_err()
    );

    Ok(())
}
