// SPDX-License-Identifier: Apache-2.0
// Standard-dialect compiled expressions: `Engine::compile_expr` (Eval
// mode) and `Engine::compile_expr_checked` (Compile mode) parse, lower,
// fold (and, when checked, type/name-check) once and return a reusable
// `Expression`. All cases run on both Walk and Vm and assert concrete
// value kinds (`IntVal` vs `NumVal` are distinct in `value_equal`).
//
// Contract anchors:
// - `compile_expr(source).eval(ctx)` == `eval_expr(inst, source, ctx)`
//   for values and error wording, including compile-time parse errors.
// - `compile_expr_checked(source, ctx).eval(ctx2)` ==
//   `eval_expr_checked(inst, source, ctx2)` for values and runtime
//   errors; static errors match `eval_expr_checked` and
//   `check_expr_checked` verbatim. `ctx` is used only at compile time
//   for the name check; evaluation always uses the runtime context.
// - `Expression::compile` rebuilds in the original dialect and resets
//   the cached Vm program.
// - Classic `Engine::compile` / `Engine::eval` behavior is unchanged.

///|
fn ce_bytes(s : String) -> Bytes {
  // ASCII-only helper: build bytes directly (String::to_bytes is UTF-16).
  let arr : Array[Byte] = s.to_array().map(fn(c) { c.to_int().to_byte() })
  Bytes::from_array(arr)
}

///|
fn ce_repeat(s : String, n : Int32) -> String {
  let out = StringBuilder()
  for _ in 0..<n {
    out.write_string(s)
  }
  out.to_string()
}

///|
fn ce_mode_name(mode : @engine.EngineMode) -> String {
  match mode {
    @engine.Walk => "walk"
    @engine.Vm => "vm"
  }
}

///|
fn ce_engine(mode : @engine.EngineMode) -> @engine.Engine {
  let inst = @engine.new()
  @engine.Engine::set_engine(inst, mode)
  inst
}

///|
fn ce_nums_ctx(vals : Array[Int64]) -> @ast.Value {
  let xs : Array[@ast.Value] = []
  for v in vals {
    xs.push(@ast.IntVal(v))
  }
  @ast.ObjectVal([("nums", @ast.ArrayVal(xs))])
}

///|
fn ce_ctx() -> @ast.Value {
  @ast.ObjectVal([
    ("x", @ast.NumVal(3.0)),
    ("name", @ast.StrVal("Archer")),
    ("user", @ast.ObjectVal([("name", @ast.StrVal("Alice"))])),
    (
      "nums",
      @ast.ArrayVal([
        @ast.IntVal(1L),
        @ast.IntVal(2L),
        @ast.IntVal(3L),
        @ast.IntVal(4L),
        @ast.IntVal(5L),
      ]),
    ),
    (
      "fnums",
      @ast.ArrayVal([
        @ast.NumVal(1.0),
        @ast.NumVal(2.0),
        @ast.NumVal(3.0),
        @ast.NumVal(4.0),
        @ast.NumVal(5.0),
      ]),
    ),
    (
      "users",
      @ast.ArrayVal([
        @ast.ObjectVal([
          ("name", @ast.StrVal("Alice")),
          ("age", @ast.IntVal(30L)),
        ]),
        @ast.ObjectVal([("name", @ast.StrVal("Bob")), ("age", @ast.IntVal(15L))]),
        @ast.ObjectVal([("name", @ast.StrVal("Cyx")), ("age", @ast.IntVal(24L))]),
      ]),
    ),
    ("value", @ast.StrVal("{\"a\":{}}")),
    ("code", @ast.StrVal("not-base64")),
  ])
}

///|
fn ce_good_runtime_ctx() -> @ast.Value {
  @ast.ObjectVal([
    ("value", @ast.StrVal("{\"a\":{\"b\":[1,2]}}")),
    ("code", @ast.StrVal("aGVsbG8=")),
  ])
}

///|
fn ce_ten_objects_ctx() -> @ast.Value {
  let xs : Array[@ast.Value] = []
  for i in 1..<11 {
    xs.push(@ast.ObjectVal([("a", @ast.IntVal(i.to_int64()))]))
  }
  @ast.ObjectVal([("arr", @ast.ArrayVal(xs))])
}

///|
fn ce_filtered_objects() -> @ast.Value {
  let xs : Array[@ast.Value] = []
  for i in 3..<11 {
    xs.push(@ast.ObjectVal([("a", @ast.IntVal(i.to_int64()))]))
  }
  @ast.ArrayVal(xs)
}

///|
fn ce_userfn_defs() -> Array[@engine.UserFunctionDef] {
  [
    @engine.UserFunctionDef::{ name: "double", params: None, body: "x * 2", },
    @engine.UserFunctionDef::{
      name: "tax",
      params: Some(["price", "rate"]),
      body: "price * rate",
    },
    @engine.UserFunctionDef::{
      name: "mod",
      params: Some(["a", "b"]),
      body: "a % b",
    },
  ]
}

///|
fn ce_engine_with_userfns(
  mode : @engine.EngineMode,
  checked : Bool,
) -> @engine.Engine {
  let inst = ce_engine(mode)
  try {
    if checked {
      ignore(
        @engine.Engine::add_expression_functions_checked(
          inst,
          ce_userfn_defs(),
          None,
        ),
      )
    } else {
      ignore(
        @engine.Engine::add_expression_functions(inst, ce_userfn_defs(), None),
      )
    }
  } catch {
    @engine.EngineErr(m) => abort("user function registration failed: " + m)
  }
  inst
}

// --- result capture helpers: errors stay as exact message strings ---

///|
fn ce_eval_result(
  expr : @engine.Expression,
  ctx : @ast.Value,
) -> Result[@ast.Value, String] {
  Ok(expr.eval(ctx)) catch {
    @engine.EngineErr(m) => Err(m)
  }
}

///|
fn ce_compile_result(
  inst : @engine.Engine,
  src : String,
) -> Result[@engine.Expression, String] {
  Ok(@engine.Engine::compile_expr(inst, src)) catch {
    @engine.EngineErr(m) => Err(m)
  }
}

///|
fn ce_compile_checked_result(
  inst : @engine.Engine,
  src : String,
  ctx : @ast.Value,
) -> Result[@engine.Expression, String] {
  Ok(@engine.Engine::compile_expr_checked(inst, src, ctx)) catch {
    @engine.EngineErr(m) => Err(m)
  }
}

///|
fn ce_check_result(
  inst : @engine.Engine,
  src : String,
  ctx : @ast.Value,
) -> Result[Unit, String] {
  Ok(@engine.Engine::check_expr_checked(inst, src, ctx)) catch {
    @engine.EngineErr(m) => Err(m)
  }
}

///|
fn ce_eval_expr_result(
  inst : @engine.Engine,
  src : String,
  ctx : @ast.Value,
) -> Result[@ast.Value, String] {
  Ok(@engine.Engine::eval_expr(inst, src, ctx)) catch {
    @engine.EngineErr(m) => Err(m)
  }
}

///|
fn ce_eval_checked_result(
  inst : @engine.Engine,
  src : String,
  ctx : @ast.Value,
) -> Result[@ast.Value, String] {
  Ok(@engine.Engine::eval_expr_checked(inst, src, ctx)) catch {
    @engine.EngineErr(m) => Err(m)
  }
}

///|
fn ce_compile_classic_result(
  inst : @engine.Engine,
  src : String,
) -> Result[@engine.Expression, String] {
  Ok(@engine.Engine::compile(inst, src)) catch {
    @engine.EngineErr(m) => Err(m)
  }
}

///|
fn ce_eval_classic_result(
  inst : @engine.Engine,
  src : String,
  ctx : @ast.Value,
) -> Result[@ast.Value, String] {
  Ok(@engine.Engine::eval(inst, src, ctx)) catch {
    @engine.EngineErr(m) => Err(m)
  }
}

///|
fn ce_recompile_result(expr : @engine.Expression) -> Result[Unit, String] {
  Ok(expr.compile()) catch {
    @engine.EngineErr(m) => Err(m)
  }
}

///|
fn ce_eval_default_result(
  expr : @engine.Expression,
) -> Result[@ast.Value, String] {
  Ok(expr.eval_default()) catch {
    @engine.EngineErr(m) => Err(m)
  }
}

///|
fn[T] ce_expect_ok(result : Result[T, String], label : String) -> T {
  match result {
    Ok(v) => v
    Err(m) => abort(label + ": unexpected error: " + m)
  }
}

///|
fn[T] ce_expect_error(
  result : Result[T, String],
  expected : String,
  label : String,
) -> Unit {
  match result {
    Err(m) =>
      if m != expected {
        abort(label + ": expected error [" + expected + "], got [" + m + "]")
      }
    Ok(_) => abort(label + ": expected error [" + expected + "], got success")
  }
}

// --- typed value rendering and assertions ---

///|
fn ce_repr(v : @ast.Value) -> String {
  match v {
    @ast.IntVal(x) => "IntVal(" + x.to_string() + ")"
    @ast.NumVal(d) => {
      let shown = if d != d {
        "NaN"
      } else if d == 1.0 / 0.0 {
        "Inf"
      } else if d == -1.0 / 0.0 {
        "-Inf"
      } else {
        d.to_string()
      }
      "NumVal(" + shown + ")"
    }
    @ast.BoolVal(b) => "BoolVal(" + (if b { "true" } else { "false" }) + ")"
    @ast.StrVal(s) => "StrVal(" + s + ")"
    @ast.BytesVal(b) => {
      let parts : Array[String] = []
      for i in 0..<b.length() {
        parts.push(b[i].to_int().to_string())
      }
      "BytesVal([" + parts.join(",") + "])"
    }
    @ast.ArrayVal(xs) => {
      let parts : Array[String] = []
      for x in xs {
        parts.push(ce_repr(x))
      }
      "ArrayVal([" + parts.join(",") + "])"
    }
    @ast.ObjectVal(ps) => {
      let parts : Array[String] = []
      for kv in ps {
        let (k, x) = kv
        parts.push(k + ":" + ce_repr(x))
      }
      "ObjectVal({" + parts.join(",") + "})"
    }
    @ast.NullVal => "NullVal"
    @ast.UndefVal => "UndefVal"
  }
}

///|
fn ce_assert_value(
  got : @ast.Value,
  expected : @ast.Value,
  label : String,
) -> Unit {
  // value_equal is kind-strict: IntVal(3) != NumVal(3.0).
  if !@ast.value_equal(got, expected) {
    abort(label + ": expected " + ce_repr(expected) + ", got " + ce_repr(got))
  }
}

///|
fn ce_assert_int(got : @ast.Value, expected : Int64, label : String) -> Unit {
  match got {
    @ast.IntVal(x) =>
      if x != expected {
        abort(
          label +
          ": expected IntVal(" +
          expected.to_string() +
          "), got " +
          ce_repr(got),
        )
      }
    other =>
      abort(
        label +
        ": expected IntVal(" +
        expected.to_string() +
        "), got " +
        ce_repr(other),
      )
  }
}

///|
fn ce_assert_num(got : @ast.Value, expected : Double, label : String) -> Unit {
  match got {
    @ast.NumVal(x) => {
      let ok = x == expected || (x != x && expected != expected)
      if !ok {
        abort(
          label +
          ": expected NumVal(" +
          expected.to_string() +
          "), got " +
          ce_repr(got),
        )
      }
    }
    other =>
      abort(
        label +
        ": expected NumVal(" +
        expected.to_string() +
        "), got " +
        ce_repr(other),
      )
  }
}

///|
fn ce_expect_stats(
  inst : @engine.Engine,
  expected : Array[(String, Int32)],
  label : String,
) -> Unit {
  let stats = @engine.Engine::budget_stats(inst)
  if stats.length() != expected.length() {
    abort(
      label +
      ": expected " +
      expected.length().to_string() +
      " budget stats entries, got " +
      stats.length().to_string(),
    )
  }
  for i in 0..<stats.length() {
    if stats[i] != expected[i] {
      let (reason, count) = stats[i]
      let (want_reason, want_count) = expected[i]
      abort(
        label +
        ": budget stat[" +
        i.to_string() +
        "] expected (" +
        want_reason +
        ", " +
        want_count.to_string() +
        "), got (" +
        reason +
        ", " +
        count.to_string() +
        ")",
      )
    }
  }
}

///|
fn ce_positioned(msg_line : String, src : String, dots : Int32) -> String {
  let caret = StringBuilder()
  for _ in 0..<dots {
    caret.write_string(".")
  }
  msg_line + "\n | " + src + "\n | " + caret.to_string() + "^"
}

// --- shared expectation helpers across Walk and Vm ---

///|
/// Eval-mode compiled expression (`compile_expr`): the one-shot
/// `eval_expr` baseline and two evaluations of the compiled handle must
/// all produce the expected typed value on both engines.
fn ce_expect_value_both(
  src : String,
  ctx : @ast.Value,
  expected : @ast.Value,
  label : String,
) -> Unit {
  for mode in [@engine.Walk, @engine.Vm] {
    let which = ce_mode_name(mode)
    let tag = label + " [" + which + "]"
    let base = ce_expect_ok(
      ce_eval_expr_result(ce_engine(mode), src, ctx),
      tag + " eval_expr",
    )
    ce_assert_value(base, expected, tag + " eval_expr")
    let e = ce_expect_ok(
      ce_compile_result(ce_engine(mode), src),
      tag + " compile_expr",
    )
    for round in 1..<3 {
      let got = ce_expect_ok(
        ce_eval_result(e, ctx),
        tag + " compiled eval " + round.to_string(),
      )
      ce_assert_value(
        got,
        expected,
        tag + " compiled eval " + round.to_string(),
      )
    }
  }
}

///|
/// Checked compiled expression (`compile_expr_checked`): one-shot
/// `eval_expr_checked`, the Eval-mode one-shot, `check_expr_checked` and
/// two evaluations of the compiled handle must agree.
fn ce_expect_checked_value_both(
  src : String,
  ctx : @ast.Value,
  expected : @ast.Value,
  label : String,
) -> Unit {
  for mode in [@engine.Walk, @engine.Vm] {
    let which = ce_mode_name(mode)
    let tag = label + " [" + which + "]"
    let base = ce_expect_ok(
      ce_eval_checked_result(ce_engine(mode), src, ctx),
      tag + " eval_expr_checked",
    )
    ce_assert_value(base, expected, tag + " eval_expr_checked")
    let evalbase = ce_expect_ok(
      ce_eval_expr_result(ce_engine(mode), src, ctx),
      tag + " eval_expr",
    )
    ce_assert_value(evalbase, expected, tag + " eval_expr")
    ce_expect_ok(
      ce_check_result(ce_engine(mode), src, ctx),
      tag + " check_expr_checked",
    )
    let e = ce_expect_ok(
      ce_compile_checked_result(ce_engine(mode), src, ctx),
      tag + " compile_expr_checked",
    )
    for round in 1..<3 {
      let got = ce_expect_ok(
        ce_eval_result(e, ctx),
        tag + " checked eval " + round.to_string(),
      )
      ce_assert_value(got, expected, tag + " checked eval " + round.to_string())
    }
  }
}

///|
/// Compile-time error in Eval mode: both `eval_expr` and `compile_expr`
/// reject the source with the identical message on both engines.
fn ce_expect_compile_error_eval_both(
  src : String,
  expected : String,
  label : String,
) -> Unit {
  for mode in [@engine.Walk, @engine.Vm] {
    let which = ce_mode_name(mode)
    let tag = label + " [" + which + "]"
    ce_expect_error(
      ce_eval_expr_result(ce_engine(mode), src, ce_ctx()),
      expected,
      tag + " eval_expr",
    )
    ce_expect_error(
      ce_compile_result(ce_engine(mode), src),
      expected,
      tag + " compile_expr",
    )
  }
}

///|
/// Static check error: `eval_expr_checked`, `check_expr_checked` and
/// `compile_expr_checked` must all report the identical message on both
/// engines.
fn ce_expect_compile_error_checked_both(
  src : String,
  ctx : @ast.Value,
  expected : String,
  label : String,
) -> Unit {
  for mode in [@engine.Walk, @engine.Vm] {
    let which = ce_mode_name(mode)
    let tag = label + " [" + which + "]"
    ce_expect_error(
      ce_eval_checked_result(ce_engine(mode), src, ctx),
      expected,
      tag + " eval_expr_checked",
    )
    ce_expect_error(
      ce_check_result(ce_engine(mode), src, ctx),
      expected,
      tag + " check_expr_checked",
    )
    ce_expect_error(
      ce_compile_checked_result(ce_engine(mode), src, ctx),
      expected,
      tag + " compile_expr_checked",
    )
  }
}

///|
/// Runtime error in Eval mode: compilation succeeds and every evaluation
/// raises the same message as the one-shot `eval_expr`.
fn ce_expect_runtime_error_eval_both(
  src : String,
  ctx : @ast.Value,
  expected : String,
  label : String,
) -> Unit {
  for mode in [@engine.Walk, @engine.Vm] {
    let which = ce_mode_name(mode)
    let tag = label + " [" + which + "]"
    ce_expect_error(
      ce_eval_expr_result(ce_engine(mode), src, ctx),
      expected,
      tag + " eval_expr",
    )
    let e = ce_expect_ok(
      ce_compile_result(ce_engine(mode), src),
      tag + " compile_expr",
    )
    ce_expect_error(ce_eval_result(e, ctx), expected, tag + " compiled eval")
    ce_expect_error(
      ce_eval_result(e, ctx),
      expected,
      tag + " compiled eval repeat",
    )
  }
}

///|
/// Runtime error in Checked mode: compile-time check and check-only
/// entry accept the source; evaluation raises the same message as the
/// one-shot `eval_expr_checked`.
fn ce_expect_runtime_error_checked_both(
  src : String,
  ctx : @ast.Value,
  expected : String,
  label : String,
) -> Unit {
  for mode in [@engine.Walk, @engine.Vm] {
    let which = ce_mode_name(mode)
    let tag = label + " [" + which + "]"
    ce_expect_error(
      ce_eval_checked_result(ce_engine(mode), src, ctx),
      expected,
      tag + " eval_expr_checked",
    )
    ce_expect_ok(
      ce_check_result(ce_engine(mode), src, ctx),
      tag + " check_expr_checked",
    )
    let e = ce_expect_ok(
      ce_compile_checked_result(ce_engine(mode), src, ctx),
      tag + " compile_expr_checked",
    )
    ce_expect_error(ce_eval_result(e, ctx), expected, tag + " compiled eval")
    ce_expect_error(
      ce_eval_result(e, ctx),
      expected,
      tag + " compiled eval repeat",
    )
  }
}

///|
fn ce_checked_compile_error_on(
  inst : @engine.Engine,
  src : String,
  ctx : @ast.Value,
  expected : String,
  label : String,
) -> Unit {
  ce_expect_error(
    ce_eval_checked_result(inst, src, ctx),
    expected,
    label + " eval_expr_checked",
  )
  ce_expect_error(
    ce_check_result(inst, src, ctx),
    expected,
    label + " check_expr_checked",
  )
  ce_expect_error(
    ce_compile_checked_result(inst, src, ctx),
    expected,
    label + " compile_expr_checked",
  )
}

// =====================================================================
// 1. Report boundary: check_expr_checked accepted let/slice, classic
//    compile rejected it; the new checked compiled expression works.
// =====================================================================

///|
test "compiled: report let-slice boundary works checked and repeatedly on both engines" {
  let ctx = ce_nums_ctx([1L, 2L, 3L])
  let src = "let n = 2; nums[:n]"
  let expected = @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L)])
  // check_expr_checked accepts the standard-dialect source.
  ce_expect_ok(
    ce_check_result(@engine.new(), src, ctx),
    "check_expr_checked let/slice",
  )
  // Classic compile rejects the same source (the reported mismatch).
  ce_expect_error(
    ce_compile_classic_result(@engine.new(), src),
    "Invalid expression token: =",
    "classic compile let/slice",
  )
  for mode in [@engine.Walk, @engine.Vm] {
    let which = ce_mode_name(mode)
    let tag = "let-slice [" + which + "]"
    // One-shot entries agree with expected values.
    ce_assert_value(
      ce_expect_ok(
        ce_eval_checked_result(ce_engine(mode), src, ctx),
        tag + " eval_expr_checked",
      ),
      expected,
      tag + " eval_expr_checked",
    )
    ce_assert_value(
      ce_expect_ok(
        ce_eval_expr_result(ce_engine(mode), src, ctx),
        tag + " eval_expr",
      ),
      expected,
      tag + " eval_expr",
    )
    // compile_expr_checked once, evaluate repeatedly.
    let e = ce_expect_ok(
      ce_compile_checked_result(ce_engine(mode), src, ctx),
      tag + " compile_expr_checked",
    )
    for round in 1..<4 {
      let got = ce_expect_ok(
        ce_eval_result(e, ctx),
        tag + " eval round " + round.to_string(),
      )
      ce_assert_value(got, expected, tag + " eval round " + round.to_string())
    }
    // compile_expr (Eval mode) also compiles let/slice once and reuses it.
    let ev = ce_expect_ok(
      ce_compile_result(ce_engine(mode), src),
      tag + " compile_expr",
    )
    for round in 1..<3 {
      let got = ce_expect_ok(
        ce_eval_result(ev, ctx),
        tag + " eval-mode round " + round.to_string(),
      )
      ce_assert_value(
        got,
        expected,
        tag + " eval-mode round " + round.to_string(),
      )
    }
    // Runtime context supplies different data than the compile check ctx.
    let big_ctx = ce_nums_ctx([10L, 20L, 30L, 40L])
    let big_expected = @ast.ArrayVal([@ast.IntVal(10L), @ast.IntVal(20L)])
    let got_big = ce_expect_ok(ce_eval_result(e, big_ctx), tag + " runtime ctx")
    ce_assert_value(got_big, big_expected, tag + " runtime ctx")
    ce_assert_value(
      ce_expect_ok(
        ce_eval_checked_result(ce_engine(mode), src, big_ctx),
        tag + " baseline runtime ctx",
      ),
      big_expected,
      tag + " baseline runtime ctx",
    )
  }
}

// =====================================================================
// 2. Typed int/float values, literals, let bindings and env arithmetic.
// =====================================================================

///|
test "compiled: typed int and float values match eval_expr on both engines" {
  let ctx = ce_ctx()
  let cases : Array[(String, @ast.Value)] = [
    ("1 + 2", @ast.IntVal(3L)),
    ("1 + 2 * 3", @ast.IntVal(7L)),
    ("let n = 2; n * 3", @ast.IntVal(6L)),
    ("let a = 1; let b = a + 1; a + b", @ast.IntVal(3L)),
    ("let x = 1; let x = x + 1; x", @ast.IntVal(2L)),
    ("1.5 + 2", @ast.NumVal(3.5)),
    ("10 / 4", @ast.NumVal(2.5)),
    ("2 ** 10", @ast.NumVal(1024.0)),
    ("10 % 3", @ast.IntVal(1L)),
    ("x + 1", @ast.NumVal(4.0)),
    ("type(2)", @ast.StrVal("int")),
    ("type(2.0)", @ast.StrVal("float")),
    ("int(2.9)", @ast.IntVal(2L)),
    ("float(2)", @ast.NumVal(2.0)),
    ("9007199254740993 + 1", @ast.IntVal(9007199254740994L)),
    ("let nums = [4, 5, 6]; nums[1]", @ast.IntVal(5L)),
    ("1..3", @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L), @ast.IntVal(3L)])),
    ("b\"abc\"[0]", @ast.IntVal(97L)),
    ("len(\"abc\")", @ast.IntVal(3L)),
    ("upper(name)", @ast.StrVal("ARCHER")),
    (
      "sort([3,1,2])",
      @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L), @ast.IntVal(3L)]),
    ),
    ("toJSON(b\"a\")", @ast.StrVal("\"YQ==\"")),
    ("1 in [1.0]", @ast.BoolVal(true)),
    ("not true", @ast.BoolVal(false)),
    ("\"hello\" contains \"ell\"", @ast.BoolVal(true)),
  ]
  for (src, expected) in cases {
    ce_expect_value_both(src, ctx, expected, "typed " + src)
  }
  // Explicit kind checks: IntVal and NumVal print identically.
  for mode in [@engine.Walk, @engine.Vm] {
    let which = ce_mode_name(mode)
    let inst = ce_engine(mode)
    let int_e = ce_expect_ok(
      ce_compile_result(inst, "1 + 2"),
      "int kind compile",
    )
    ce_assert_int(
      ce_expect_ok(ce_eval_result(int_e, ctx), "int kind eval"),
      3L,
      "1 + 2 is IntVal [" + which + "]",
    )
    let float_e = ce_expect_ok(
      ce_compile_result(inst, "10 / 4"),
      "float kind compile",
    )
    ce_assert_num(
      ce_expect_ok(ce_eval_result(float_e, ctx), "float kind eval"),
      2.5,
      "10 / 4 is NumVal [" + which + "]",
    )
    let env_e = ce_expect_ok(
      ce_compile_result(inst, "x + 1"),
      "env kind compile",
    )
    ce_assert_num(
      ce_expect_ok(ce_eval_result(env_e, ctx), "env kind eval"),
      4.0,
      "x + 1 is NumVal [" + which + "]",
    )
    let let_e = ce_expect_ok(
      ce_compile_result(inst, "let x = 2; x * 3"),
      "let kind compile",
    )
    ce_assert_int(
      ce_expect_ok(ce_eval_result(let_e, ctx), "let kind eval"),
      6L,
      "let int arithmetic is IntVal [" + which + "]",
    )
    let big_e = ce_expect_ok(
      ce_compile_result(inst, "9007199254740993 + 1"),
      "big int compile",
    )
    ce_assert_int(
      ce_expect_ok(ce_eval_result(big_e, ctx), "big int eval"),
      9007199254740994L,
      "big int stays exact [" + which + "]",
    )
  }
}

// =====================================================================
// 3. Slices, predicates, pipes, optional chains, ?? and ternary.
// =====================================================================

///|
test "compiled: slices, predicates, pipes and optional chains match eval_expr" {
  let ctx = ce_ctx()
  let cases : Array[(String, @ast.Value)] = [
    // Array / string / bytes slices, including a let-bound bound.
    ("nums[1:3]", @ast.ArrayVal([@ast.IntVal(2L), @ast.IntVal(3L)])),
    ("nums[:2]", @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L)])),
    (
      "nums[2:]",
      @ast.ArrayVal([@ast.IntVal(3L), @ast.IntVal(4L), @ast.IntVal(5L)]),
    ),
    ("nums[-2:]", @ast.ArrayVal([@ast.IntVal(4L), @ast.IntVal(5L)])),
    (
      "nums[:]",
      @ast.ArrayVal([
        @ast.IntVal(1L),
        @ast.IntVal(2L),
        @ast.IntVal(3L),
        @ast.IntVal(4L),
        @ast.IntVal(5L),
      ]),
    ),
    ("let n = 2; nums[:n]", @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L)])),
    ("\"hello\"[1:3]", @ast.StrVal("el")),
    ("\"hello\"[-2:]", @ast.StrVal("lo")),
    ("b\"abc\"[1:3]", @ast.BytesVal(ce_bytes("bc"))),
    ("b\"abc\"[:2]", @ast.BytesVal(ce_bytes("ab"))),
    ("b\"abc\"[-1]", @ast.IntVal(99L)),
    // Predicate aggregates over typed int arrays and bytes.
    (
      "map(nums, # * 2)",
      @ast.ArrayVal([
        @ast.IntVal(2L),
        @ast.IntVal(4L),
        @ast.IntVal(6L),
        @ast.IntVal(8L),
        @ast.IntVal(10L),
      ]),
    ),
    (
      "filter(nums, # > 2)",
      @ast.ArrayVal([@ast.IntVal(3L), @ast.IntVal(4L), @ast.IntVal(5L)]),
    ),
    ("count(nums, # > 2)", @ast.IntVal(3L)),
    ("sum(nums)", @ast.IntVal(15L)),
    ("sum(fnums)", @ast.NumVal(15.0)),
    ("sum(nums, # * #)", @ast.IntVal(55L)),
    ("reduce(nums, #acc + #)", @ast.IntVal(15L)),
    ("let n = 2; count(nums, # > n)", @ast.IntVal(3L)),
    (
      "let k = 2; map(nums, # * k)",
      @ast.ArrayVal([
        @ast.IntVal(2L),
        @ast.IntVal(4L),
        @ast.IntVal(6L),
        @ast.IntVal(8L),
        @ast.IntVal(10L),
      ]),
    ),
    ("filter(users, {.age >= 18}) | len()", @ast.IntVal(2L)),
    (
      "filter(b\"abc\", # > 97)",
      @ast.ArrayVal([@ast.IntVal(98L), @ast.IntVal(99L)]),
    ),
    ("sum(b\"abc\")", @ast.IntVal(294L)),
    ("count(b\"abc\", # > 97)", @ast.IntVal(2L)),
    // Pipes and bracket predicates.
    (
      "nums | map(# * 2)",
      @ast.ArrayVal([
        @ast.IntVal(2L),
        @ast.IntVal(4L),
        @ast.IntVal(6L),
        @ast.IntVal(8L),
        @ast.IntVal(10L),
      ]),
    ),
    ("nums | filter(# > 2) | sum()", @ast.IntVal(12L)),
    ("nums | first()", @ast.IntVal(1L)),
    (
      "users | filter(.age >= 18) | map(.name)",
      @ast.ArrayVal([@ast.StrVal("Alice"), @ast.StrVal("Cyx")]),
    ),
    ("users | filter(.age >= 18) | map(.name) | first()", @ast.StrVal("Alice")),
    ("users[.age >= 18].name", @ast.StrVal("Alice")),
    // Optional chains, coalesce and ternary.
    ("name ?? \"none\"", @ast.StrVal("Archer")),
    ("missing ?? \"none\"", @ast.StrVal("none")),
    ("user?.name ?? \"nobody\"", @ast.StrVal("Alice")),
    ("user?.missing ?? \"none\"", @ast.StrVal("none")),
    ("true ? 1 : 2", @ast.IntVal(1L)),
    ("x > 2 ? 1.5 : 2", @ast.NumVal(1.5)),
    ("if x > 2 { 1 } else { 10 }", @ast.IntVal(1L)),
    ("1 + 2 ?? 3", @ast.IntVal(3L)),
  ]
  for (src, expected) in cases {
    ce_expect_value_both(src, ctx, expected, "expr " + src)
  }
}

// =====================================================================
// 4. Checked compile of valid programs matches eval_expr_checked.
// =====================================================================

///|
test "compiled: checked compile valid programs match eval_expr_checked" {
  let ctx = ce_ctx()
  let cases : Array[(String, @ast.Value)] = [
    ("let n = 2; nums[:n]", @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L)])),
    (
      "let n = 4; nums[:n]",
      @ast.ArrayVal([
        @ast.IntVal(1L),
        @ast.IntVal(2L),
        @ast.IntVal(3L),
        @ast.IntVal(4L),
      ]),
    ),
    ("nums[1:3]", @ast.ArrayVal([@ast.IntVal(2L), @ast.IntVal(3L)])),
    ("nums[:2]", @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L)])),
    (
      "nums[2:]",
      @ast.ArrayVal([@ast.IntVal(3L), @ast.IntVal(4L), @ast.IntVal(5L)]),
    ),
    ("nums[-2:]", @ast.ArrayVal([@ast.IntVal(4L), @ast.IntVal(5L)])),
    ("\"hello\"[1:3]", @ast.StrVal("el")),
    ("b\"abc\"[1:3]", @ast.BytesVal(ce_bytes("bc"))),
    ("b\"abc\"[1]", @ast.IntVal(98L)),
    (
      "map(nums, # * 2)",
      @ast.ArrayVal([
        @ast.IntVal(2L),
        @ast.IntVal(4L),
        @ast.IntVal(6L),
        @ast.IntVal(8L),
        @ast.IntVal(10L),
      ]),
    ),
    (
      "filter(nums, # > 2)",
      @ast.ArrayVal([@ast.IntVal(3L), @ast.IntVal(4L), @ast.IntVal(5L)]),
    ),
    ("count(nums, # > 2)", @ast.IntVal(3L)),
    ("sum(nums)", @ast.IntVal(15L)),
    ("sum(fnums)", @ast.NumVal(15.0)),
    ("sum(nums, # * #)", @ast.IntVal(55L)),
    ("reduce(nums, #acc + #)", @ast.IntVal(15L)),
    ("let n = 2; count(nums, # > n)", @ast.IntVal(3L)),
    (
      "let k = 2; map(nums, # * k)",
      @ast.ArrayVal([
        @ast.IntVal(2L),
        @ast.IntVal(4L),
        @ast.IntVal(6L),
        @ast.IntVal(8L),
        @ast.IntVal(10L),
      ]),
    ),
    ("filter(users, {.age >= 18}) | len()", @ast.IntVal(2L)),
    (
      "users | filter(.age >= 18) | map(.name)",
      @ast.ArrayVal([@ast.StrVal("Alice"), @ast.StrVal("Cyx")]),
    ),
    ("users | filter(.age >= 18) | map(.name) | first()", @ast.StrVal("Alice")),
    ("nums | map(# * 2) | sum()", @ast.IntVal(30L)),
    ("name ?? \"none\"", @ast.StrVal("Archer")),
    ("user?.name ?? \"nobody\"", @ast.StrVal("Alice")),
    ("user?.missing ?? \"none\"", @ast.StrVal("none")),
    ("true ? 1 : 2", @ast.IntVal(1L)),
    ("x > 2 ? 1.5 : 2", @ast.NumVal(1.5)),
    ("if x > 2 { 1 } else { 10 }", @ast.IntVal(1L)),
    ("1 + 2 ?? 3", @ast.IntVal(3L)),
    ("1 + 2", @ast.IntVal(3L)),
    ("10 / 4", @ast.NumVal(2.5)),
    ("1.5 + 2", @ast.NumVal(3.5)),
    ("x + 1", @ast.NumVal(4.0)),
    ("type(2)", @ast.StrVal("int")),
    ("type(2.0)", @ast.StrVal("float")),
    ("int(2.9)", @ast.IntVal(2L)),
    ("float(2)", @ast.NumVal(2.0)),
    ("len(\"abc\")", @ast.IntVal(3L)),
    ("len(b\"abc\")", @ast.IntVal(3L)),
    ("upper(name)", @ast.StrVal("ARCHER")),
    (
      "sort([3,1,2])",
      @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L), @ast.IntVal(3L)]),
    ),
    ("toJSON(b\"a\")", @ast.StrVal("\"YQ==\"")),
    ("string(b\"abc\")", @ast.StrVal("97,98,99")),
    ("1 in [1.0]", @ast.BoolVal(true)),
    ("b\"a\" == b\"a\"", @ast.BoolVal(true)),
    ("1..3", @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L), @ast.IntVal(3L)])),
  ]
  for (src, expected) in cases {
    ce_expect_checked_value_both(src, ctx, expected, "checked " + src)
  }
}

// =====================================================================
// 5. Checked compile static errors match eval_expr_checked and
//    check_expr_checked verbatim (position + caret layout included).
// =====================================================================

///|
test "compiled: checked static errors match eval_expr_checked and check_expr_checked" {
  let ctx = ce_ctx()
  let cases : Array[(String, String)] = [
    ("", "parse error at 1:1: unexpected end of expression"),
    (" ", "parse error at 1:2: unexpected end of expression"),
    ("1 +", "parse error at 1:4: unexpected end of expression"),
    (
      "1 ?? 2 + 3", "parse error at 1:8: Operator (+) and coalesce expressions (??) cannot be mixed. Wrap either by parentheses.",
    ),
    (
      "1 + \"a\"",
      ce_positioned(
        "invalid operation: + (mismatched types int and string) (1:3)", "1 + \"a\"",
        2,
      ),
    ),
    (
      "\"a\" - 1",
      ce_positioned(
        "invalid operation: - (mismatched types string and int) (1:5)", "\"a\" - 1",
        4,
      ),
    ),
    (
      "let x = 1; x + \"a\"",
      ce_positioned(
        "invalid operation: + (mismatched types int and string) (1:14)", "let x = 1; x + \"a\"",
        13,
      ),
    ),
    (
      "not 1",
      ce_positioned(
        "invalid operation: not (mismatched type int) (1:1)", "not 1", 0,
      ),
    ),
    (
      "!1",
      ce_positioned("invalid operation: ! (mismatched type int) (1:1)", "!1", 0),
    ),
    (
      "1 && true",
      ce_positioned(
        "invalid operation: && (mismatched types int and bool) (1:3)", "1 && true",
        2,
      ),
    ),
    (
      "if 1 { 2 } else { 3 }",
      ce_positioned(
        "non-bool expression (type int) used as condition (1:4)", "if 1 { 2 } else { 3 }",
        3,
      ),
    ),
    (
      "1 ? 2 : 3",
      ce_positioned(
        "non-bool expression (type int) used as condition (1:1)", "1 ? 2 : 3", 0,
      ),
    ),
    (
      "b\"a\" + b\"b\"",
      ce_positioned(
        "invalid operation: + (mismatched types []uint8 and []uint8) (1:6)", "b\"a\" + b\"b\"",
        5,
      ),
    ),
    (
      "len(5)",
      ce_positioned("invalid argument for len (type int) (1:1)", "len(5)", 0),
    ),
    (
      "int(true)",
      ce_positioned(
        "invalid argument for int (type bool) (1:1)", "int(true)", 0,
      ),
    ),
    (
      "filter(5, # > 0)",
      ce_positioned(
        "invalid argument for filter (type int) (1:1)", "filter(5, # > 0)", 0,
      ),
    ),
    (
      "1 in [\"a\"]",
      ce_positioned(
        "cannot use int as type string in array (1:3)", "1 in [\"a\"]", 2,
      ),
    ),
    (
      "true in [1]",
      ce_positioned(
        "cannot use bool as type int in array (1:6)", "true in [1]", 5,
      ),
    ),
    (
      "1 in {a: 1}",
      ce_positioned(
        "cannot use int as type string in map key (1:3)", "1 in {a: 1}", 2,
      ),
    ),
    ("zz + 1", "unknown name zz"),
    ("missing", "unknown name missing"),
    (
      "nosuch(1)",
      ce_positioned("unknown function nosuch (1:1)", "nosuch(1)", 0),
    ),
  ]
  for (src, expected) in cases {
    ce_expect_compile_error_checked_both(src, ctx, expected, "static " + src)
  }
}

// =====================================================================
// 6. Eval mode skips static checks: unknown names/type errors surface
//    at eval exactly like eval_expr, while Checked mode rejects names
//    at compile time.
// =====================================================================

///|
test "compiled: Eval mode skips static checks while Checked mode rejects unknown names" {
  let ctx = ce_ctx()
  for mode in [@engine.Walk, @engine.Vm] {
    let which = ce_mode_name(mode)
    let tag = "eval-mode [" + which + "]"
    // compile_expr does not reject unknown names or static type errors.
    let e_name = ce_expect_ok(
      ce_compile_result(ce_engine(mode), "zz"),
      tag + " compile zz",
    )
    ce_assert_value(
      ce_expect_ok(ce_eval_result(e_name, ctx), tag + " eval zz"),
      @ast.UndefVal,
      tag + " eval zz is UndefVal",
    )
    let e_add = ce_expect_ok(
      ce_compile_result(ce_engine(mode), "zz + 1"),
      tag + " compile zz + 1",
    )
    ce_expect_error(
      ce_eval_result(e_add, ctx),
      "invalid operation: nil + int",
      tag + " eval zz + 1",
    )
    // The one-shot eval_expr behaves identically.
    ce_expect_error(
      ce_eval_expr_result(ce_engine(mode), "zz + 1", ctx),
      "invalid operation: nil + int",
      tag + " eval_expr zz + 1",
    )
    let e_mix = ce_expect_ok(
      ce_compile_result(ce_engine(mode), "1 + \"a\""),
      tag + " compile 1 + string",
    )
    ce_expect_error(
      ce_eval_result(e_mix, ctx),
      "invalid operation: int + string",
      tag + " eval 1 + string",
    )
    // Checked compilation rejects the same sources at compile time.
    ce_expect_error(
      ce_compile_checked_result(ce_engine(mode), "zz", ctx),
      "unknown name zz",
      tag + " compile_expr_checked zz",
    )
    ce_expect_error(
      ce_compile_checked_result(ce_engine(mode), "zz + 1", ctx),
      "unknown name zz",
      tag + " compile_expr_checked zz + 1",
    )
    ce_expect_error(
      ce_check_result(ce_engine(mode), "zz", ctx),
      "unknown name zz",
      tag + " check_expr_checked zz",
    )
    ce_expect_error(
      ce_compile_checked_result(ce_engine(mode), "1 + \"a\"", ctx),
      ce_positioned(
        "invalid operation: + (mismatched types int and string) (1:3)", "1 + \"a\"",
        2,
      ),
      tag + " compile_expr_checked 1 + string",
    )
  }
  // Eval-mode runtime values that a static check would reject.
  ce_expect_value_both("1 && true", ctx, @ast.BoolVal(true), "eval lenient &&")
  ce_expect_value_both("len(5)", ctx, @ast.IntVal(0L), "eval lenient len")
  ce_expect_value_both(
    "1 in {a: 1}",
    ctx,
    @ast.BoolVal(false),
    "eval lenient in map",
  )
  ce_expect_value_both(
    "true ? 1 : \"a\"",
    ctx,
    @ast.IntVal(1L),
    "eval lenient ternary",
  )
  ce_expect_value_both("nums[9]", ctx, @ast.UndefVal, "eval out-of-range index")
  ce_expect_value_both(
    "1 / 0",
    ctx,
    @ast.NumVal(1.0 / 0.0),
    "eval float div zero",
  )
}

///|
test "compiled: Eval mode runtime errors match eval_expr after a successful compile" {
  let ctx = ce_ctx()
  let cases : Array[(String, String)] = [
    ("1 + \"a\"", "invalid operation: int + string"),
    ("let x = 1; x + \"a\"", "invalid operation: int + string"),
    ("zz + 1", "invalid operation: nil + int"),
    ("nosuch(1)", "Jexl Function nosuch is not defined."),
    ("nums[1.5:3]", "slice bounds must be integers"),
    ("1 % 0", "integer divide by zero"),
    ("b\"a\" + b\"b\"", "invalid operation: []uint8 + []uint8"),
  ]
  for (src, expected) in cases {
    ce_expect_runtime_error_eval_both(src, ctx, expected, "eval runtime " + src)
  }
}

// =====================================================================
// 7. Checked compile defers dynamic errors to eval; compile-time ctx
//    is only for names and the compiled expression is reusable.
// =====================================================================

///|
test "compiled: checked dynamic errors surface at eval and reuse survives failures" {
  let bad_ctx = ce_ctx()
  let good_ctx = ce_good_runtime_ctx()
  let json_path = "json_path_query(value, \"$.a.b[*]\")"
  let decode = "decode(code, \"base64\")"
  // Runtime-only failures are not compile/check errors.
  ce_expect_runtime_error_checked_both(
    json_path, bad_ctx, "jsonpath: unknown key b", "checked json_path bad",
  )
  ce_expect_runtime_error_checked_both(
    decode, bad_ctx, "decode: fail to decode base64 string: illegal base64 data",
    "checked base64 bad",
  )
  ce_expect_runtime_error_checked_both(
    "nums[1.5:3]", bad_ctx, "slice bounds must be integers", "checked slice float bound",
  )
  ce_expect_runtime_error_checked_both(
    "1 % 0", bad_ctx, "integer divide by zero", "checked integer mod zero",
  )
  // Reuse: compile checked once, fail against bad ctx, then succeed
  // against a different runtime ctx without recompiling.
  for mode in [@engine.Walk, @engine.Vm] {
    let which = ce_mode_name(mode)
    let tag = "dynamic reuse [" + which + "]"
    let e_json = ce_expect_ok(
      ce_compile_checked_result(ce_engine(mode), json_path, bad_ctx),
      tag + " compile json_path",
    )
    ce_expect_error(
      ce_eval_result(e_json, bad_ctx),
      "jsonpath: unknown key b",
      tag + " json bad",
    )
    for round in 1..<3 {
      let got = ce_expect_ok(
        ce_eval_result(e_json, good_ctx),
        tag + " json good " + round.to_string(),
      )
      ce_assert_value(
        got,
        @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L)]),
        tag + " json good " + round.to_string(),
      )
    }
    let base_json = ce_expect_ok(
      ce_eval_checked_result(ce_engine(mode), json_path, good_ctx),
      tag + " baseline json good",
    )
    ce_assert_value(
      base_json,
      @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L)]),
      tag + " baseline json good",
    )
    let e_decode = ce_expect_ok(
      ce_compile_checked_result(ce_engine(mode), decode, bad_ctx),
      tag + " compile decode",
    )
    ce_expect_error(
      ce_eval_result(e_decode, bad_ctx),
      "decode: fail to decode base64 string: illegal base64 data",
      tag + " decode bad",
    )
    let got_hello = ce_expect_ok(
      ce_eval_result(e_decode, good_ctx),
      tag + " decode good",
    )
    ce_assert_value(
      got_hello,
      @ast.BytesVal(ce_bytes("hello")),
      tag + " decode good",
    )
  }
  // Checked compile accepts plain runtime values too.
  ce_expect_checked_value_both(
    "nums[9]",
    bad_ctx,
    @ast.UndefVal,
    "checked out-of-range index",
  )
  ce_expect_checked_value_both(
    "1 / 0",
    bad_ctx,
    @ast.NumVal(1.0 / 0.0),
    "checked float div zero",
  )
}

// =====================================================================
// 8. User functions: values, checked arity/unknown-call errors and
//    unchecked runtime arity behavior on both engines.
// =====================================================================

///|
test "compiled: user functions evaluate and reuse across runtime contexts" {
  let ctx = @ast.ObjectVal([
    ("x", @ast.IntVal(3L)),
    ("price", @ast.IntVal(100L)),
    ("rate", @ast.NumVal(0.1)),
    ("a", @ast.IntVal(11L)),
    ("b", @ast.IntVal(2L)),
  ])
  let cases : Array[(String, @ast.Value)] = [
    ("double(x)", @ast.IntVal(6L)),
    ("tax(price, rate)", @ast.NumVal(10.0)),
    ("mod(a, b)", @ast.IntVal(1L)),
    ("let y = 4; double(y)", @ast.IntVal(8L)),
    ("x | double()", @ast.IntVal(6L)),
    ("double(x) + 1", @ast.IntVal(7L)),
  ]
  for mode in [@engine.Walk, @engine.Vm] {
    let which = ce_mode_name(mode)
    let tag = "userfn [" + which + "]"
    for (src, expected) in cases {
      // One-shot checked baseline, then compiled checked twice.
      let base = ce_expect_ok(
        ce_eval_checked_result(ce_engine_with_userfns(mode, true), src, ctx),
        tag + " eval_expr_checked " + src,
      )
      ce_assert_value(base, expected, tag + " eval_expr_checked " + src)
      let e = ce_expect_ok(
        ce_compile_checked_result(ce_engine_with_userfns(mode, true), src, ctx),
        tag + " compile_expr_checked " + src,
      )
      for round in 1..<3 {
        let got = ce_expect_ok(
          ce_eval_result(e, ctx),
          tag + " eval " + src + " round " + round.to_string(),
        )
        ce_assert_value(
          got,
          expected,
          tag + " eval " + src + " round " + round.to_string(),
        )
      }
    }
    // Runtime ctx drives the function body, not the compile-time ctx.
    let inst = ce_engine_with_userfns(mode, true)
    let e_double = ce_expect_ok(
      ce_compile_checked_result(inst, "double(x)", ctx),
      tag + " compile double(x)",
    )
    let ctx_int = @ast.ObjectVal([("x", @ast.IntVal(5L))])
    let got_int = ce_expect_ok(
      ce_eval_result(e_double, ctx_int),
      tag + " double int runtime ctx",
    )
    ce_assert_int(got_int, 10L, tag + " double int runtime ctx")
    let ctx_float = @ast.ObjectVal([("x", @ast.NumVal(5.0))])
    let got_float = ce_expect_ok(
      ce_eval_result(e_double, ctx_float),
      tag + " double float runtime ctx",
    )
    ce_assert_num(got_float, 10.0, tag + " double float runtime ctx")
  }
}

///|
test "compiled: user function static arity errors and dynamic runtime errors" {
  let ctx = @ast.ObjectVal([
    ("x", @ast.IntVal(3L)),
    ("price", @ast.IntVal(100L)),
    ("rate", @ast.NumVal(0.1)),
    ("a", @ast.IntVal(11L)),
    ("b", @ast.IntVal(2L)),
  ])
  let ctx_zero = @ast.ObjectVal([
    ("a", @ast.IntVal(11L)),
    ("b", @ast.IntVal(0L)),
  ])
  for mode in [@engine.Walk, @engine.Vm] {
    let which = ce_mode_name(mode)
    let tag = "userfn-err [" + which + "]"
    // Checked calls reject unknown functions and wrong arity at compile.
    let inst = ce_engine_with_userfns(mode, true)
    ce_checked_compile_error_on(
      inst,
      "nosuch(1)",
      ctx,
      ce_positioned("unknown function nosuch (1:1)", "nosuch(1)", 0),
      tag + " unknown function",
    )
    ce_checked_compile_error_on(
      inst,
      "double()",
      ctx,
      ce_positioned(
        "invalid number of arguments for double (expected 1, got 0) (1:1)", "double()",
        0,
      ),
      tag + " double arity 0",
    )
    ce_checked_compile_error_on(
      inst,
      "double(x, x)",
      ctx,
      ce_positioned(
        "invalid number of arguments for double (expected 1, got 2) (1:1)", "double(x, x)",
        0,
      ),
      tag + " double arity 2",
    )
    ce_checked_compile_error_on(
      inst,
      "tax(price)",
      ctx,
      ce_positioned(
        "invalid number of arguments for tax (expected 2, got 1) (1:1)", "tax(price)",
        0,
      ),
      tag + " tax arity 1",
    )
    // Eval-mode compile_expr accepts those calls; the legacy runtime
    // dispatches them (extra args ignored, missing args become nil).
    let e_arity = ce_expect_ok(
      ce_compile_result(ce_engine_with_userfns(mode, true), "double()"),
      tag + " compile double()",
    )
    ce_expect_error(
      ce_eval_result(e_arity, ctx),
      "function \"double\": invalid operation: nil * int",
      tag + " eval double()",
    )
    let e_extra = ce_expect_ok(
      ce_compile_result(ce_engine_with_userfns(mode, true), "double(x, x)"),
      tag + " compile double(x, x)",
    )
    let got_extra = ce_expect_ok(
      ce_eval_result(e_extra, ctx),
      tag + " eval double(x, x)",
    )
    ce_assert_int(got_extra, 6L, tag + " eval double(x, x)")
    // Runtime error inside a user function body happens at eval, on the
    // compiled checked handle, with the function name prefix.
    let e_mod = ce_expect_ok(
      ce_compile_checked_result(
        ce_engine_with_userfns(mode, true),
        "mod(a, b)",
        ctx,
      ),
      tag + " compile mod(a, b)",
    )
    ce_expect_error(
      ce_eval_result(e_mod, ctx_zero),
      "function \"mod\": integer divide by zero",
      tag + " mod zero",
    )
    ce_expect_error(
      ce_eval_checked_result(
        ce_engine_with_userfns(mode, true),
        "mod(a, b)",
        ctx_zero,
      ),
      "function \"mod\": integer divide by zero",
      tag + " baseline mod zero",
    )
    // Plain (unchecked-body) registration also feeds compile-time arity
    // checks and compiled evaluation.
    let plain_inst = ce_engine_with_userfns(mode, false)
    ce_checked_compile_error_on(
      plain_inst,
      "double()",
      ctx,
      ce_positioned(
        "invalid number of arguments for double (expected 1, got 0) (1:1)", "double()",
        0,
      ),
      tag + " plain registration arity",
    )
    let e_plain = ce_expect_ok(
      ce_compile_checked_result(plain_inst, "double(x)", ctx),
      tag + " plain registration compile double(x)",
    )
    ce_assert_int(
      ce_expect_ok(
        ce_eval_result(e_plain, ctx),
        tag + " plain registration eval double(x)",
      ),
      6L,
      tag + " plain registration eval double(x)",
    )
  }
}

// =====================================================================
// 9. Empty sources and compile-time max_nodes budgets mirror eval_expr.
// =====================================================================

///|
test "compiled: empty sources mirror eval_expr parse errors" {
  let ctx = ce_ctx()
  for
    (src, expected) in [
      ("", "parse error at 1:1: unexpected end of expression"),
      (" ", "parse error at 1:2: unexpected end of expression"),
    ] {
    ce_expect_compile_error_eval_both(src, expected, "empty eval")
    ce_expect_compile_error_checked_both(src, ctx, expected, "empty checked")
  }
  // Parse errors are ordinary errors, not resource-gate events.
  let inst = ce_engine(@engine.Walk)
  ce_expect_error(
    ce_compile_result(inst, ""),
    "parse error at 1:1: unexpected end of expression",
    "empty stats",
  )
  ce_expect_stats(inst, [], "empty compile does not count a budget hit")
  let inst2 = ce_engine(@engine.Vm)
  ce_expect_error(
    ce_compile_checked_result(inst2, "", ctx),
    "parse error at 1:1: unexpected end of expression",
    "empty checked stats",
  )
  ce_expect_stats(
    inst2,
    [],
    "empty checked compile does not count a budget hit",
  )
}

///|
test "compiled: Eval mode parse errors match eval_expr at compile time" {
  ce_expect_compile_error_eval_both(
    "1 +", "parse error at 1:4: unexpected end of expression", "eval parse 1 +",
  )
  ce_expect_compile_error_eval_both(
    "1 ?? 2 + 3", "parse error at 1:8: Operator (+) and coalesce expressions (??) cannot be mixed. Wrap either by parentheses.",
    "eval parse ?? mixing",
  )
  // The parser's exact wording is taken from eval_expr and must match
  // compile_expr verbatim.
  let predicate_index_err = match
    ce_eval_expr_result(ce_engine(@engine.Walk), "nums[#]", ce_ctx()) {
    Err(m) => m
    Ok(_) => abort("nums[#] should be a parse error")
  }
  ce_expect_compile_error_eval_both(
    "nums[#]", predicate_index_err, "eval parse predicate index",
  )
}

///|
test "compiled: compile-time max_nodes budget mirrors eval_expr" {
  let ctx = ce_ctx()
  let src = "1 + 1"
  let expected = "parse error at 1:1: expression is too large (more than 1 nodes)"
  for mode in [@engine.Walk, @engine.Vm] {
    let which = ce_mode_name(mode)
    let tag = "nodes [" + which + "]"
    // Eval mode: compile_expr pays the parse budget at compile time and
    // records one violation per failed compile.
    let inst = ce_engine(mode)
    @engine.Engine::set_limits(inst, 1, 0, 0)
    ce_expect_error(
      ce_compile_result(inst, src),
      expected,
      tag + " compile_expr",
    )
    ce_expect_stats(inst, [("nodes", 1)], tag + " compile_expr stats")
    ce_expect_error(
      ce_compile_result(inst, src),
      expected,
      tag + " compile_expr again",
    )
    ce_expect_stats(inst, [("nodes", 2)], tag + " compile_expr stats twice")
    // The one-shot eval_expr baseline records exactly the same.
    let base = ce_engine(mode)
    @engine.Engine::set_limits(base, 1, 0, 0)
    ce_expect_error(
      ce_eval_expr_result(base, src, ctx),
      expected,
      tag + " eval_expr",
    )
    ce_expect_stats(base, [("nodes", 1)], tag + " eval_expr stats")
    // Checked compile mode, check-only and eval_expr_checked all agree.
    let cinst = ce_engine(mode)
    @engine.Engine::set_limits(cinst, 1, 0, 0)
    ce_expect_error(
      ce_compile_checked_result(cinst, src, ctx),
      expected,
      tag + " compile_expr_checked",
    )
    ce_expect_stats(cinst, [("nodes", 1)], tag + " compile_expr_checked stats")
    let chk = ce_engine(mode)
    @engine.Engine::set_limits(chk, 1, 0, 0)
    ce_expect_error(
      ce_check_result(chk, src, ctx),
      expected,
      tag + " check_expr_checked",
    )
    ce_expect_stats(chk, [("nodes", 1)], tag + " check_expr_checked stats")
    let evchk = ce_engine(mode)
    @engine.Engine::set_limits(evchk, 1, 0, 0)
    ce_expect_error(
      ce_eval_checked_result(evchk, src, ctx),
      expected,
      tag + " eval_expr_checked",
    )
    ce_expect_stats(evchk, [("nodes", 1)], tag + " eval_expr_checked stats")
  }
}

// =====================================================================
// 10. Eval-time max_depth / max_steps budgets apply to every eval and
//     report through budget_stats like eval_expr.
// =====================================================================

///|
test "compiled: max_depth applies per evaluation on both engines" {
  let ctx = ce_ctx()
  // 60 nested unary ops: 60 is even, so at a generous depth the result is
  // `!...!x` == BoolVal(true) for truthy x.
  let deep = ce_repeat("!", 60) + "x"
  let deep_expected = @ast.BoolVal(true)
  let expected = "expression is too deep (more than 50 levels)"
  for mode in [@engine.Walk, @engine.Vm] {
    let which = ce_mode_name(mode)
    let tag = "depth [" + which + "]"
    // Eval mode.
    let inst = ce_engine(mode)
    @engine.Engine::set_limits(inst, 0, 50, 0)
    let e = ce_expect_ok(ce_compile_result(inst, deep), tag + " compile_expr")
    ce_expect_error(
      ce_eval_result(e, ctx),
      expected,
      tag + " compile_expr eval",
    )
    ce_expect_stats(inst, [("depth", 1)], tag + " first eval stats")
    ce_expect_error(
      ce_eval_result(e, ctx),
      expected,
      tag + " compile_expr eval again",
    )
    ce_expect_stats(inst, [("depth", 2)], tag + " second eval stats")
    // Raising the budget lets the same compiled handle succeed.
    @engine.Engine::set_limits(inst, 0, 200, 0)
    ce_assert_value(
      ce_expect_ok(ce_eval_result(e, ctx), tag + " compiled eval at depth 200"),
      deep_expected,
      tag + " compiled eval at depth 200",
    )
    ce_expect_stats(inst, [("depth", 2)], tag + " stats after success")
    // Eval-mode one-shot baseline matches message and stats.
    let base = ce_engine(mode)
    @engine.Engine::set_limits(base, 0, 50, 0)
    ce_expect_error(
      ce_eval_expr_result(base, deep, ctx),
      expected,
      tag + " eval_expr",
    )
    ce_expect_stats(base, [("depth", 1)], tag + " eval_expr stats")
    // Checked mode: depth is an eval-time budget, so compile succeeds.
    let cinst = ce_engine(mode)
    @engine.Engine::set_limits(cinst, 0, 50, 0)
    ce_expect_ok(
      ce_check_result(ce_engine(mode), deep, ctx),
      tag + " check_expr_checked depth",
    )
    let ce = ce_expect_ok(
      ce_compile_checked_result(cinst, deep, ctx),
      tag + " compile_expr_checked",
    )
    ce_expect_error(ce_eval_result(ce, ctx), expected, tag + " checked eval")
    ce_expect_error(
      ce_eval_result(ce, ctx),
      expected,
      tag + " checked eval again",
    )
    ce_expect_stats(cinst, [("depth", 2)], tag + " checked eval stats")
    @engine.Engine::set_limits(cinst, 0, 200, 0)
    ce_assert_value(
      ce_expect_ok(ce_eval_result(ce, ctx), tag + " checked eval at depth 200"),
      deep_expected,
      tag + " checked eval at depth 200",
    )
  }
}

///|
test "compiled: max_steps applies per evaluation on both engines" {
  let ctx = ce_ten_objects_ctx()
  // Relative filtering charges one unit per subject element (10), over
  // the 5-unit budget; at 20 units the same compiled handle succeeds.
  let src = "arr[.a > 2]"
  let expected = "memory budget exceeded"
  let expected_ok = ce_filtered_objects()
  for mode in [@engine.Walk, @engine.Vm] {
    let which = ce_mode_name(mode)
    let tag = "steps [" + which + "]"
    let inst = ce_engine(mode)
    @engine.Engine::set_limits(inst, 0, 0, 5)
    let e = ce_expect_ok(ce_compile_result(inst, src), tag + " compile_expr")
    ce_expect_error(
      ce_eval_result(e, ctx),
      expected,
      tag + " compile_expr eval",
    )
    ce_expect_stats(inst, [("memory", 1)], tag + " first eval stats")
    ce_expect_error(
      ce_eval_result(e, ctx),
      expected,
      tag + " compile_expr eval again",
    )
    ce_expect_stats(inst, [("memory", 2)], tag + " second eval stats")
    @engine.Engine::set_limits(inst, 0, 0, 20)
    ce_assert_value(
      ce_expect_ok(ce_eval_result(e, ctx), tag + " compiled eval at steps 20"),
      expected_ok,
      tag + " compiled eval at steps 20",
    )
    ce_expect_stats(inst, [("memory", 2)], tag + " stats after success")
    let base = ce_engine(mode)
    @engine.Engine::set_limits(base, 0, 0, 5)
    ce_expect_error(
      ce_eval_expr_result(base, src, ctx),
      expected,
      tag + " eval_expr",
    )
    ce_expect_stats(base, [("memory", 1)], tag + " eval_expr stats")
    // Checked mode compiles the source; the step budget trips at eval.
    let cinst = ce_engine(mode)
    @engine.Engine::set_limits(cinst, 0, 0, 5)
    ce_expect_ok(
      ce_check_result(ce_engine(mode), src, ctx),
      tag + " check_expr_checked steps",
    )
    let ce = ce_expect_ok(
      ce_compile_checked_result(cinst, src, ctx),
      tag + " compile_expr_checked",
    )
    ce_expect_error(ce_eval_result(ce, ctx), expected, tag + " checked eval")
    ce_expect_error(
      ce_eval_result(ce, ctx),
      expected,
      tag + " checked eval again",
    )
    ce_expect_stats(cinst, [("memory", 2)], tag + " checked eval stats")
    @engine.Engine::set_limits(cinst, 0, 0, 20)
    ce_assert_value(
      ce_expect_ok(ce_eval_result(ce, ctx), tag + " checked eval at steps 20"),
      expected_ok,
      tag + " checked eval at steps 20",
    )
  }
}

// =====================================================================
// 11. Vm/Walk reuse across runtime contexts and after failed evals.
// =====================================================================

///|
test "compiled: expressions are reusable across runtime contexts on Walk and Vm" {
  for mode in [@engine.Walk, @engine.Vm] {
    let which = ce_mode_name(mode)
    let tag = "reuse [" + which + "]"
    let inst = ce_engine(mode)
    let compile_ctx = ce_nums_ctx([1L, 2L, 3L, 4L, 5L])
    let e = ce_expect_ok(
      ce_compile_checked_result(inst, "let n = 2; nums[:n]", compile_ctx),
      tag + " compile let/slice",
    )
    for
      (vals, expected) in [
        (
          [1L, 2L, 3L, 4L, 5L],
          @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L)]),
        ),
        ([10L, 20L, 30L], @ast.ArrayVal([@ast.IntVal(10L), @ast.IntVal(20L)])),
        ([7L, 8L], @ast.ArrayVal([@ast.IntVal(7L), @ast.IntVal(8L)])),
      ] {
      let ctx = ce_nums_ctx(vals)
      let got = ce_expect_ok(ce_eval_result(e, ctx), tag + " eval")
      ce_assert_value(got, expected, tag + " eval")
      ce_assert_value(
        ce_expect_ok(
          ce_eval_checked_result(ce_engine(mode), "let n = 2; nums[:n]", ctx),
          tag + " baseline",
        ),
        expected,
        tag + " baseline",
      )
    }
    // Eval mode reuses too.
    let ev = ce_expect_ok(
      ce_compile_result(inst, "let n = 2; nums[:n]"),
      tag + " compile_expr let/slice",
    )
    for
      (vals, expected) in [
        ([10L, 20L, 30L], @ast.ArrayVal([@ast.IntVal(10L), @ast.IntVal(20L)])),
        ([7L, 8L], @ast.ArrayVal([@ast.IntVal(7L), @ast.IntVal(8L)])),
      ] {
      let ctx = ce_nums_ctx(vals)
      ce_assert_value(
        ce_expect_ok(ce_eval_result(ev, ctx), tag + " eval-mode eval"),
        expected,
        tag + " eval-mode eval",
      )
    }
    // A failed eval leaves the compiled handle reusable.
    let comp_ctx = @ast.ObjectVal([("x", @ast.NumVal(3.0))])
    let e_mod = ce_expect_ok(
      ce_compile_checked_result(inst, "10 % x", comp_ctx),
      tag + " compile 10 % x",
    )
    ce_expect_error(
      ce_eval_result(e_mod, @ast.ObjectVal([("x", @ast.IntVal(0L))])),
      "integer divide by zero",
      tag + " mod zero",
    )
    ce_assert_int(
      ce_expect_ok(
        ce_eval_result(e_mod, @ast.ObjectVal([("x", @ast.IntVal(4L))])),
        tag + " mod 4",
      ),
      2L,
      tag + " mod 4",
    )
    ce_assert_int(
      ce_expect_ok(
        ce_eval_result(e_mod, @ast.ObjectVal([("x", @ast.IntVal(3L))])),
        tag + " mod 3",
      ),
      1L,
      tag + " mod 3",
    )
  }
}

// =====================================================================
// 12. Expression::compile rebuilds in the original dialect; checked
//     expressions re-run the compile pipeline against their ctx.
// =====================================================================

///|
test "compiled: Expression::compile preserves dialect and rechecks checked handles" {
  let compile_ctx = ce_ctx()
  for mode in [@engine.Walk, @engine.Vm] {
    let which = ce_mode_name(mode)
    let tag = "recompile [" + which + "]"
    // Eval-mode dialect: let/slice stays standard across recompiles
    // (classic compile would reject `=`).
    let inst = ce_engine(mode)
    let e_eval = ce_expect_ok(
      ce_compile_result(inst, "let n = 2; nums[:n]"),
      tag + " compile_expr",
    )
    let first = ce_expect_ok(
      ce_eval_result(e_eval, ce_nums_ctx([1L, 2L, 3L, 4L, 5L])),
      tag + " eval before compile",
    )
    ce_assert_value(
      first,
      @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L)]),
      tag + " eval before compile",
    )
    e_eval.compile()
    let second = ce_expect_ok(
      ce_eval_result(e_eval, ce_nums_ctx([10L, 20L, 30L])),
      tag + " eval after compile",
    )
    ce_assert_value(
      second,
      @ast.ArrayVal([@ast.IntVal(10L), @ast.IntVal(20L)]),
      tag + " eval after compile",
    )
    e_eval.compile()
    let third = ce_expect_ok(
      ce_eval_result(e_eval, ce_nums_ctx([7L, 8L])),
      tag + " eval after second compile",
    )
    ce_assert_value(
      third,
      @ast.ArrayVal([@ast.IntVal(7L), @ast.IntVal(8L)]),
      tag + " eval after second compile",
    )
    // Checked dialect: recompiling re-parses and re-checks (a parse
    // budget lowered after the first compile trips on compile()).
    let cinst = ce_engine(mode)
    let e_checked = ce_expect_ok(
      ce_compile_checked_result(cinst, "let n = 2; nums[:n]", compile_ctx),
      tag + " compile_expr_checked",
    )
    ce_assert_value(
      ce_expect_ok(
        ce_eval_result(e_checked, compile_ctx),
        tag + " checked eval",
      ),
      @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L)]),
      tag + " checked eval",
    )
    // Same lowered parse budget on a fresh one-shot engine produces the
    // reference error text for the recompile.
    let base_inst = ce_engine(mode)
    @engine.Engine::set_limits(base_inst, 1, 0, 0)
    let expected_err = match
      ce_eval_checked_result(base_inst, "let n = 2; nums[:n]", compile_ctx) {
      Err(m) => m
      Ok(_) => abort(tag + " baseline expected compile budget error")
    }
    @engine.Engine::set_limits(cinst, 1, 0, 0)
    ce_expect_error(
      ce_recompile_result(e_checked),
      expected_err,
      tag + " recompile checked under max_nodes",
    )
    ce_expect_stats(cinst, [("nodes", 1)], tag + " recompile budget stats")
    // Restoring the budget lets recompilation and reuse continue.
    @engine.Engine::set_limits(cinst, 0, 0, 0)
    ce_expect_ok(ce_recompile_result(e_checked), tag + " recompile restored")
    ce_assert_value(
      ce_expect_ok(
        ce_eval_result(e_checked, ce_nums_ctx([10L, 20L, 30L])),
        tag + " checked eval after recompile",
      ),
      @ast.ArrayVal([@ast.IntVal(10L), @ast.IntVal(20L)]),
      tag + " checked eval after recompile",
    )
    ce_expect_stats(
      cinst,
      [("nodes", 1)],
      tag + " stats preserved after restore",
    )
    // A checked handle keeps its compile-time ctx for rechecking: the
    // runtime ctx below is different (and even empty does not matter at
    // recompile time).
    let cctx = @ast.ObjectVal([("a", @ast.IntVal(1L))])
    let e_ctx = ce_expect_ok(
      ce_compile_checked_result(cinst, "a + 1", cctx),
      tag + " compile checked a + 1",
    )
    ce_expect_ok(ce_recompile_result(e_ctx), tag + " recompile keeps name ctx")
    ce_assert_int(
      ce_expect_ok(
        ce_eval_result(e_ctx, @ast.ObjectVal([("a", @ast.IntVal(41L))])),
        tag + " compiled ctx separation after recompile",
      ),
      42L,
      tag + " compiled ctx separation after recompile",
    )
  }
}

// =====================================================================
// 13. Compile-time ctx validates names only; eval always uses the
//     runtime ctx (values and types).
// =====================================================================

///|
test "compiled: compile-time ctx checks names while eval uses runtime ctx" {
  let ctx_compile = @ast.ObjectVal([
    ("a", @ast.IntVal(1L)),
    ("b", @ast.IntVal(100L)),
  ])
  let ctx_runtime = @ast.ObjectVal([("a", @ast.IntVal(41L))])
  let ctx_runtime_b = @ast.ObjectVal([("b", @ast.IntVal(5L))])
  let ctx_empty = @ast.ObjectVal([])
  let ctx_str = @ast.ObjectVal([("a", @ast.StrVal("x"))])
  let ctx_float = @ast.ObjectVal([("a", @ast.NumVal(1.5))])
  for mode in [@engine.Walk, @engine.Vm] {
    let which = ce_mode_name(mode)
    let tag = "ctx-separation [" + which + "]"
    let inst = ce_engine(mode)
    let e = ce_expect_ok(
      ce_compile_checked_result(inst, "a + 1", ctx_compile),
      tag + " compile a + 1",
    )
    // The compile-time ctx is used for names only: eval reads values
    // from the runtime ctx.
    ce_assert_int(
      ce_expect_ok(
        ce_eval_result(e, ctx_compile),
        tag + " eval with compile ctx",
      ),
      2L,
      tag + " compile ctx value",
    )
    ce_assert_int(
      ce_expect_ok(
        ce_eval_result(e, ctx_runtime),
        tag + " eval with runtime ctx",
      ),
      42L,
      tag + " runtime ctx value",
    )
    ce_assert_num(
      ce_expect_ok(
        ce_eval_result(e, ctx_float),
        tag + " eval with float runtime ctx",
      ),
      2.5,
      tag + " runtime float value",
    )
    ce_expect_error(
      ce_eval_result(e, ctx_str),
      "invalid operation: string + int",
      tag + " runtime string value is a dynamic error",
    )
    ce_expect_error(
      ce_eval_result(e, ctx_empty),
      "invalid operation: nil + int",
      tag + " missing runtime name is a dynamic error",
    )
    // The one-shot checked entry rejects the same empty ctx statically
    // because there it checks names against the evaluation ctx.
    ce_expect_error(
      ce_eval_checked_result(ce_engine(mode), "a + 1", ctx_empty),
      "unknown name a",
      tag + " one-shot checked empty ctx",
    )
    // Names are checked only against ctx_compile: `b` exists in the
    // runtime ctx below but not in the compile-time ctx.
    ce_expect_error(
      ce_compile_checked_result(ce_engine(mode), "b + 1", ctx_runtime),
      "unknown name b",
      tag + " compile b with ctx lacking b",
    )
    let e_b = ce_expect_ok(
      ce_compile_checked_result(inst, "b + 1", ctx_runtime_b),
      tag + " compile b with ctx having b",
    )
    ce_assert_int(
      ce_expect_ok(
        ce_eval_result(e_b, ctx_compile),
        tag + " eval b runtime ctx",
      ),
      101L,
      tag + " eval b runtime ctx",
    )
    // compile_expr (Eval mode) has no compile-time ctx at all.
    let ev = ce_expect_ok(
      ce_compile_result(inst, "a + 1"),
      tag + " compile_expr a + 1",
    )
    ce_assert_int(
      ce_expect_ok(
        ce_eval_result(ev, ctx_runtime),
        tag + " eval-mode runtime ctx",
      ),
      42L,
      tag + " eval-mode runtime ctx",
    )
    ce_assert_int(
      ce_expect_ok(
        ce_eval_result(ev, ctx_compile),
        tag + " eval-mode compile ctx as runtime",
      ),
      2L,
      tag + " eval-mode compile ctx as runtime",
    )
    ce_expect_error(
      ce_eval_result(ev, ctx_empty),
      "invalid operation: nil + int",
      tag + " eval-mode missing runtime name",
    )
    // Runtime value kinds are dynamic, not frozen from the compile ctx.
    let e_mul = ce_expect_ok(
      ce_compile_checked_result(inst, "a * 2", ctx_compile),
      tag + " compile a * 2",
    )
    ce_assert_int(
      ce_expect_ok(
        ce_eval_result(e_mul, @ast.ObjectVal([("a", @ast.IntVal(5L))])),
        tag + " a * 2 int runtime ctx",
      ),
      10L,
      tag + " a * 2 int runtime ctx",
    )
    ce_assert_num(
      ce_expect_ok(
        ce_eval_result(e_mul, @ast.ObjectVal([("a", @ast.NumVal(2.5))])),
        tag + " a * 2 float runtime ctx",
      ),
      5.0,
      tag + " a * 2 float runtime ctx",
    )
    // Recompilation re-checks names against the captured compile ctx.
    ce_expect_ok(ce_recompile_result(e_b), tag + " recompile b + 1")
    ce_assert_int(
      ce_expect_ok(
        ce_eval_result(e_b, ctx_compile),
        tag + " eval b after recompile",
      ),
      101L,
      tag + " eval b after recompile",
    )
  }
}

// =====================================================================
// 14. Classic compile/eval behavior is unchanged, and Vm program
//     caching resets on Expression::compile.
// =====================================================================

///|
test "compiled: classic compile and eval stay classic; recompile resets Vm program" {
  let empty_ctx = @ast.ObjectVal([])
  // Classic literals stay NumVal (legacy JS semantics), even on Vm and
  // across repeated evaluations of the same Expression.
  for mode in [@engine.Walk, @engine.Vm] {
    let which = ce_mode_name(mode)
    let tag = "classic [" + which + "]"
    let e = ce_expect_ok(
      ce_compile_classic_result(ce_engine(mode), "1 + 2"),
      tag + " compile 1 + 2",
    )
    ce_assert_num(
      ce_expect_ok(ce_eval_result(e, empty_ctx), tag + " eval 1 + 2"),
      3.0,
      tag + " eval 1 + 2",
    )
    ce_assert_num(
      ce_expect_ok(ce_eval_result(e, empty_ctx), tag + " eval 1 + 2 again"),
      3.0,
      tag + " eval 1 + 2 again",
    )
    ce_assert_num(
      ce_expect_ok(
        ce_eval_classic_result(ce_engine(mode), "1 + 2", empty_ctx),
        tag + " Engine::eval 1 + 2",
      ),
      3.0,
      tag + " Engine::eval 1 + 2",
    )
  }
  // Classic compile still rejects standard-dialect let/slice.
  ce_expect_error(
    ce_compile_classic_result(@engine.new(), "let n = 2; nums[:n]"),
    "Invalid expression token: =",
    "classic let/slice rejection",
  )
  // Legacy empty-expression behavior: compile succeeds with no AST and
  // eval raises the old message.
  let empty_inst = @engine.new()
  let empty_expr = ce_expect_ok(
    ce_compile_classic_result(empty_inst, ""),
    "classic empty compile",
  )
  ce_expect_error(
    ce_eval_result(empty_expr, empty_ctx),
    "Cannot evaluate an empty expression",
    "classic empty eval",
  )
  // Vm caches the compiled program (including the custom operator
  // callback) until Expression::compile rebuilds it.
  for mode in [@engine.Walk, @engine.Vm] {
    let which = ce_mode_name(mode)
    let tag = "vm-reset [" + which + "]"
    let inst = ce_engine(mode)
    @engine.Engine::add_binary_op(inst, "@@", 30, fn(a, b) {
      ignore((a, b))
      @ast.IntVal(111L)
    })
    let e = ce_expect_ok(
      ce_compile_classic_result(inst, "7 @@ 2"),
      tag + " compile custom op",
    )
    ce_assert_int(
      ce_expect_ok(ce_eval_result(e, empty_ctx), tag + " first eval"),
      111L,
      tag + " first eval",
    )
    @engine.Engine::add_binary_op(inst, "@@", 30, fn(a, b) {
      ignore((a, b))
      @ast.IntVal(222L)
    })
    let cached = ce_expect_ok(
      ce_eval_result(e, empty_ctx),
      tag + " eval after grammar change",
    )
    match mode {
      @engine.Walk =>
        ce_assert_int(cached, 222L, tag + " walk reads new op immediately")
      @engine.Vm =>
        ce_assert_int(cached, 111L, tag + " vm still uses cached program")
    }
    ce_expect_ok(
      ce_recompile_result(e),
      tag + " recompile after grammar change",
    )
    ce_assert_int(
      ce_expect_ok(ce_eval_result(e, empty_ctx), tag + " eval after recompile"),
      222L,
      tag + " eval after recompile",
    )
  }
}

// =====================================================================
// 15. eval_default on compiled standard expressions.
// =====================================================================

///|
test "compiled: eval_default evaluates standard compiled expressions" {
  let empty_ctx = @ast.ObjectVal([])
  for mode in [@engine.Walk, @engine.Vm] {
    let which = ce_mode_name(mode)
    let tag = "eval_default [" + which + "]"
    let inst = ce_engine(mode)
    let e = ce_expect_ok(
      ce_compile_result(inst, "1 + 2"),
      tag + " compile 1 + 2",
    )
    ce_assert_int(
      ce_expect_ok(ce_eval_default_result(e), tag + " eval_default first"),
      3L,
      tag + " eval_default first",
    )
    ce_assert_int(
      ce_expect_ok(ce_eval_default_result(e), tag + " eval_default second"),
      3L,
      tag + " eval_default second",
    )
    let checked = ce_expect_ok(
      ce_compile_checked_result(inst, "1 + 2", empty_ctx),
      tag + " compile checked 1 + 2",
    )
    ce_assert_int(
      ce_expect_ok(
        ce_eval_default_result(checked),
        tag + " checked eval_default",
      ),
      3L,
      tag + " checked eval_default",
    )
    // A missing name under an empty context is a runtime error, like
    // eval_expr with an empty ctx.
    let missing = ce_expect_ok(
      ce_compile_result(inst, "x + 1"),
      tag + " compile x + 1",
    )
    ce_expect_error(
      ce_eval_default_result(missing),
      "invalid operation: nil + int",
      tag + " eval_default missing name",
    )
  }
}

// =====================================================================
// 16. A failed standard recompile invalidates the handle (no stale
//     AST/program may evaluate after a compile error).
// =====================================================================

///|
test "compiled: failed standard recompile invalidates stale state" {
  let src = "let n = 2; nums[:n]"
  let ctx = ce_nums_ctx([1L, 2L, 3L])
  let expected_val = @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L)])
  for mode in [@engine.Walk, @engine.Vm] {
    let which = ce_mode_name(mode)
    let tag = "failed recompile [" + which + "]"
    // Reference error text: the same source through the one-shot
    // entry under the same parse budget.
    let base = ce_engine(mode)
    @engine.Engine::set_limits(base, 1, 0, 0)
    let expected_err = match ce_eval_expr_result(base, src, ctx) {
      Err(m) => m
      Ok(_) => abort(tag + " reference expected compile budget error")
    }
    let base_checked = ce_engine(mode)
    @engine.Engine::set_limits(base_checked, 1, 0, 0)
    let expected_checked_err = match
      ce_eval_checked_result(base_checked, src, ctx) {
      Err(m) => m
      Ok(_) => abort(tag + " checked reference expected compile budget error")
    }

    // Eval-mode handle: evaluate once, lower the budget, fail the
    // explicit recompile, then verify eval cannot run the stale AST.
    let inst = ce_engine(mode)
    let e = ce_expect_ok(ce_compile_result(inst, src), tag + " compile")
    ce_assert_value(
      ce_expect_ok(ce_eval_result(e, ctx), tag + " first eval"),
      expected_val,
      tag + " first eval",
    )
    @engine.Engine::set_limits(inst, 1, 0, 0)
    ce_expect_error(
      ce_recompile_result(e),
      expected_err,
      tag + " recompile error",
    )
    ce_expect_error(
      ce_eval_result(e, ctx),
      expected_err,
      tag + " stale eval after failed recompile",
    )
    @engine.Engine::set_limits(inst, 0, 0, 0)
    ce_assert_value(
      ce_expect_ok(ce_eval_result(e, ctx), tag + " eval after restore"),
      expected_val,
      tag + " eval after restore",
    )

    // Checked handle: identical invalidation on a failed re-check.
    let cinst = ce_engine(mode)
    let checked = ce_expect_ok(
      ce_compile_checked_result(cinst, src, ctx),
      tag + " compile checked",
    )
    ce_assert_value(
      ce_expect_ok(ce_eval_result(checked, ctx), tag + " checked first eval"),
      expected_val,
      tag + " checked first eval",
    )
    @engine.Engine::set_limits(cinst, 1, 0, 0)
    ce_expect_error(
      ce_recompile_result(checked),
      expected_checked_err,
      tag + " checked recompile error",
    )
    ce_expect_error(
      ce_eval_result(checked, ctx),
      expected_checked_err,
      tag + " checked stale eval after failed recompile",
    )
    @engine.Engine::set_limits(cinst, 0, 0, 0)
    ce_assert_value(
      ce_expect_ok(ce_eval_result(checked, ctx), tag + " checked eval restore"),
      expected_val,
      tag + " checked eval restore",
    )
  }
}
