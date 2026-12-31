// SPDX-License-Identifier: Apache-2.0
// Whitebox tests for the resource-guard state that is not visible from
// outside the package: the compiled `matches` pattern caches and their
// capacity bound.

///|
fn wb_match(inst : Engine, subject : String, pattern : String) -> Unit {
  let ctx = @ast.ObjectVal([
    ("s", @ast.StrVal(subject)),
    ("p", @ast.StrVal(pattern)),
  ])
  ignore(Ok(Engine::eval_expr(inst, "s matches p", ctx)) catch { e => Err(e) })
}

///|
test "compiled pattern cache is capacity bounded" {
  let inst = new()
  let cap = @evaluator.regex_cache_capacity()
  // Three times as many distinct patterns as the cache may hold.
  for i in 0..<(cap * 3) {
    wb_match(inst, "x", "p" + i.to_string())
  }
  assert_true(inst.grammar.regex_cache.length() <= cap)
  assert_true(inst.grammar.regex_cache.length() > 0)
  // Every pattern was valid, so nothing landed in the failure cache.
  assert_eq(inst.grammar.regex_failed.length(), 0)
}

///|
test "failed pattern cache is capacity bounded" {
  let inst = new()
  let cap = @evaluator.regex_failed_capacity()
  for i in 0..<(cap * 3) {
    // Unterminated class: always a cut, never compiled.
    wb_match(inst, "x", "[" + i.to_string())
  }
  assert_true(inst.grammar.regex_failed.length() <= cap)
  assert_eq(inst.grammar.regex_cache.length(), 0)
}

///|
test "clear_caches empties both caches and later matches still work" {
  let inst = new()
  let ctx : @ast.Value = @ast.ObjectVal([
    ("s", @ast.StrVal("hello")),
    ("p", @ast.StrVal("^h.*o$")),
  ])
  let first = Engine::eval_expr(inst, "s matches p", ctx) catch {
    EngineErr(msg) => abort("match before clearing failed: " + msg)
  }
  assert_true(@ast.value_equal(first, @ast.BoolVal(true)))
  wb_match(inst, "x", "[")
  assert_true(inst.grammar.regex_cache.length() > 0)
  assert_true(inst.grammar.regex_failed.length() > 0)
  Engine::clear_caches(inst)
  assert_eq(inst.grammar.regex_cache.length(), 0)
  assert_eq(inst.grammar.regex_failed.length(), 0)
  // Recompiles from scratch rather than failing.
  let second = Engine::eval_expr(inst, "s matches p", ctx) catch {
    EngineErr(msg) => abort("match after clearing failed: " + msg)
  }
  assert_true(@ast.value_equal(second, @ast.BoolVal(true)))
}

///|
test "compile_expr reuses the parsed AST and caches the Vm program" {
  let inst = new()
  Engine::set_engine(inst, Vm)
  let expr = Engine::compile_expr(inst, "let n = 2; nums[:n]") catch {
    EngineErr(msg) => abort("compile_expr failed: " + msg)
  }
  // Eager compile: AST is present, bytecode is compiled on first eval.
  assert_true(expr.compiled is Some(_))
  assert_true(expr.program is None)
  let ctx : @ast.Value = @ast.ObjectVal([
    ("nums", @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L), @ast.IntVal(3L)])),
  ])
  let first = expr.eval(ctx) catch {
    EngineErr(msg) => abort("eval failed: " + msg)
  }
  assert_true(expr.program is Some(_))
  let second = expr.eval(ctx) catch {
    EngineErr(msg) => abort("second eval failed: " + msg)
  }
  assert_true(@ast.value_equal(first, second))
  // Explicit recompile refreshes the AST and drops the cached program;
  // the standard dialect is preserved (let + slice still compile).
  expr.compile() catch {
    EngineErr(msg) => abort("recompile failed: " + msg)
  }
  assert_true(expr.program is None)
  let third = expr.eval(ctx) catch {
    EngineErr(msg) => abort("third eval failed: " + msg)
  }
  assert_true(@ast.value_equal(first, third))
}

///|
test "compile_expr_checked keeps its dialect across explicit recompile" {
  let inst = new()
  Engine::set_engine(inst, Vm)
  let ctx : @ast.Value = @ast.ObjectVal([
    ("nums", @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L), @ast.IntVal(3L)])),
  ])
  let expr = Engine::compile_expr_checked(inst, "let n = 2; nums[:n]", ctx) catch {
    EngineErr(msg) => abort("compile_expr_checked failed: " + msg)
  }
  expr.compile() catch {
    EngineErr(msg) => abort("recompile failed: " + msg)
  }
  let out = expr.eval(ctx) catch {
    EngineErr(msg) => abort("eval failed: " + msg)
  }
  assert_true(
    @ast.value_equal(out, @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L)])),
  )
}
