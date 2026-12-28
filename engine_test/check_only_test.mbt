// SPDX-License-Identifier: Apache-2.0
// Compile-mode check without evaluating: publish-time validation must
// not depend on a probe value satisfying runtime-only operations.

///|
fn check_only_error(
  inst : @engine.Engine,
  src : String,
  ctx : @ast.Value,
) -> String {
  try {
    @engine.Engine::check_expr_checked(inst, src, ctx)
    ""
  } catch {
    @engine.EngineErr(msg) => msg
  }
}

///|
test "check_expr_checked accepts runtime-dependent expressions without evaluating" {
  let inst = @engine.new()
  let ctx = @ast.ObjectVal([
    ("value", @ast.StrVal("{\"a\":{}}")),
    ("code", @ast.StrVal("not-base64")),
  ])
  let json_path = "json_path_query(value, \"$.a.b[*]\")"
  // The same expression fails at runtime because the probe value does
  // not have a `b` key; the check-only entry must not evaluate it.
  @engine.Engine::check_expr_checked(inst, json_path, ctx)
  let runtime_failed = try {
    ignore(@engine.Engine::eval_expr_checked(inst, json_path, ctx))
    false
  } catch {
    @engine.EngineErr(_) => true
  }
  assert_true(runtime_failed)

  let decode = "decode(code, \"base64\")"
  @engine.Engine::check_expr_checked(inst, decode, ctx)
  let decode_failed = try {
    ignore(@engine.Engine::eval_expr_checked(inst, decode, ctx))
    false
  } catch {
    @engine.EngineErr(_) => true
  }
  assert_true(decode_failed)
}

///|
test "check_expr_checked reports Compile-mode errors like eval_expr_checked" {
  let inst = @engine.new()
  let empty = @ast.ObjectVal([])
  assert_true(
    check_only_error(inst, "1 + \"a\"", empty).contains("mismatched types"),
  )
  assert_true(
    check_only_error(inst, "missing", empty).contains("unknown name missing"),
  )
  assert_true(
    check_only_error(inst, "nosuch(1)", empty).contains(
      "unknown function nosuch",
    ),
  )
  assert_true(check_only_error(inst, "1 +", empty).contains("parse error"))
  // Names resolve against the explicitly supplied env, not a fixed shape.
  let with_value = @ast.ObjectVal([("value", @ast.StrVal("{}"))])
  @engine.Engine::check_expr_checked(
    inst, "json_path_query(value, \"$.a.b[*]\")", with_value,
  )
  assert_eq(check_only_error(inst, "missing", empty), "unknown name missing")
}

///|
test "check_expr_checked applies parse budgets and works on both engines" {
  for mode in [@engine.Walk, @engine.Vm] {
    let inst = @engine.new()
    @engine.Engine::set_engine(inst, mode)
    let ctx = @ast.ObjectVal([("value", @ast.StrVal("{}"))])
    @engine.Engine::check_expr_checked(
      inst, "json_path_query(value, \"$.a.b[*]\")", ctx,
    )
    @engine.Engine::set_limits(inst, 1, 0, 0)
    assert_true(check_only_error(inst, "1 + 1", ctx).contains("too large"))
  }
}
