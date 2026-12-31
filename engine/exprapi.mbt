// SPDX-License-Identifier: Apache-2.0
// mbel engine package — expr-dialect API surface (stage 4.4).
//
// Interface-first per the stage-4.4 review: the new expr front-end
// (parse + lower) delegates to the existing dual-engine core for
// evaluation. When the checker and dedicated expr evaluation land,
// these entry points keep their signatures.

///|
/// Evaluates a standard-dialect source string: new front end
/// (lexer/parser/lower, Eval mode — no static checker) feeding the
/// dual-engine core. The instance's max_nodes budget applies at parse
/// time (token ceiling), mirroring the legacy parser path.
///
/// This is the one-shot entry. To evaluate the same source many times
/// (record/rule batches), use `Engine::compile_expr` once and call
/// `Expression::eval` per record: it skips parsing, lowering, constant
/// folding and, on Vm, bytecode compilation after the first call.
pub fn Engine::eval_expr(
  self : Engine,
  source : String,
  ctx : @ast.Value,
) -> @ast.Value raise EngineError {
  let compiled = self.compile_expr(source)
  compiled.eval(ctx)
}

///|
/// Compiles a standard-dialect source once in Eval mode (no static
/// checker) and returns a reusable `Expression`. `Expression::eval`
/// then behaves exactly like `eval_expr` — same values, error messages
/// and budgets — while reusing the parsed/lowered AST and, on Vm, the
/// compiled bytecode program across calls.
///
/// Syntax/parse errors and the parse-time `max_nodes` budget surface
/// here; evaluation-time budgets (`max_depth`, `max_steps`) surface on
/// each `eval`. Use `compile_expr_checked` when the source should be
/// statically checked once at publish/compile time.
pub fn Engine::compile_expr(
  self : Engine,
  source : String,
) -> Expression raise EngineError {
  let expr_obj = Expression::{
    engine: self,
    expr_str: source,
    dialect: Standard,
    check_ctx: None,
    compiled: None,
    program: None,
  }
  expr_obj.compile()
  expr_obj
}

///|
/// Compiles a standard-dialect source once in Compile mode: parses,
/// type-checks, lowers, and checks identifiers against `ctx`, then
/// returns a reusable `Expression`. `Expression::eval` behaves like
/// `eval_expr_checked` (same runtime semantics/errors), with static
/// checks paid once instead of per record.
///
/// `ctx` is consulted only for the compile-time name check; pass the
/// actual evaluation context to `Expression::eval` (it may carry
/// different values, but names not present here still fail the static
/// check exactly as they do for `eval_expr_checked`). Recompiling the
/// expression via `Expression::compile` re-runs the check against this
/// compile-time context, so the handle retains it for its lifetime —
/// prefer a representative name-bearing context over a large record
/// payload.
pub fn Engine::compile_expr_checked(
  self : Engine,
  source : String,
  ctx : @ast.Value,
) -> Expression raise EngineError {
  let expr_obj = Expression::{
    engine: self,
    expr_str: source,
    dialect: StandardChecked,
    check_ctx: Some(ctx),
    compiled: None,
    program: None,
  }
  expr_obj.compile()
  expr_obj
}

///|
/// Evaluates an already-lowered AST on this instance's configured
/// engine, applying constant folding and the instance budgets. The
/// Vm mode compiles per call here; use `compile_expr` / `Expression`
/// for repeated evaluations so the program is compiled once.
pub fn Engine::eval_ast(
  self : Engine,
  node : @ast.AstNode,
  ctx : @ast.Value,
) -> @ast.Value raise EngineError {
  self.guard_budget(fn() { self.eval_ast_inner(node, ctx) })
}

///|
/// The evaluation stage proper, split out so the resource guard wraps
/// exactly this stage: the parse stage has its own guard in `eval_expr`,
/// so a failure is counted once rather than twice.
fn Engine::eval_ast_inner(
  self : Engine,
  node : @ast.AstNode,
  ctx : @ast.Value,
) -> @ast.Value raise EngineError {
  let folded = @evaluator.constant_fold(node)
  let ev = @evaluator.new_evaluator_limited(
    self.grammar,
    ctx,
    self.max_depth,
    self.max_steps,
  )
  let result = try {
    match self.engine {
      Walk => ev.eval(folded)
      Vm => {
        let prog = @evaluator.compile_program(folded, self.grammar)
        @evaluator.run_program(
          prog,
          self.grammar,
          ctx,
          self.max_depth,
          self.max_steps,
        )
      }
    }
  } catch {
    @evaluator.EvalErr(msg) => raise EngineError::EngineErr(msg)
  }
  result
}

///|
/// Parses and lowers a standard-dialect source (Eval mode) without
/// evaluating it. Used by `compile_expr` and `eval_expr`; callers own
/// the budget guard.
fn Engine::compile_expr_node_eval(
  self : Engine,
  source : String,
) -> @ast.AstNode? raise EngineError {
  @expr.compile_expr_limited(source, self.max_nodes) catch {
    @evaluator.EvalErr(msg) => raise EngineError::EngineErr(msg)
  }
}

///|
/// Parses, type-checks, lowers, and applies the Compile-mode env-name
/// check without evaluating the expression. Used by `compile_expr_checked`,
/// `check_expr_checked` and `eval_expr_checked`; callers own the budget
/// guard.
fn Engine::compile_expr_node_checked(
  self : Engine,
  source : String,
  ctx : @ast.Value,
) -> @ast.AstNode? raise EngineError {
  let node = @expr.compile_expr_checked_with_functions_limited(
    source,
    self.max_nodes,
    self.userfn_arities,
    self.checker_callables(),
  ) catch {
    @evaluator.EvalErr(msg) => raise EngineError::EngineErr(msg)
  }
  match node {
    Some(n) => {
      // Compile-mode env check: identifiers must resolve (ctx keys,
      // registered pools, or let bindings) — expr "unknown name".
      strict_names(n, ctx, self.grammar, [])
      Some(n)
    }
    None => None
  }
}

///|
/// Parses, type-checks, lowers, and applies the Compile-mode env-name
/// check without evaluating the expression. Shared by
/// `check_expr_checked` so it has exactly the same static contract as
/// the checked compilation path.
fn Engine::compile_checked(
  self : Engine,
  source : String,
  ctx : @ast.Value,
) -> @ast.AstNode? raise EngineError {
  self.guard_budget(fn() { self.compile_expr_node_checked(source, ctx) })
}

///|
/// Strict (Compile-mode) check WITHOUT evaluation: parses, type-checks,
/// lowers, and validates identifiers against `ctx`, exactly like
/// `eval_expr_checked` — but never executes the expression and never
/// runs constant folding. Runtime-only failures (a JSONPath lookup
/// against a value whose shape is unknown at compile time, malformed
/// base64, division by zero, missing dynamic keys, custom callbacks)
/// therefore cannot reject the expression here.
///
/// Raises the same compile-mode errors as `eval_expr_checked` for
/// syntax errors, statically-known type mismatches, unknown names,
/// unknown calls, and user-function arity mismatches.
pub fn Engine::check_expr_checked(
  self : Engine,
  source : String,
  ctx : @ast.Value,
) -> Unit raise EngineError {
  match self.compile_checked(source, ctx) {
    Some(_) => ()
    None => raise EngineError::EngineErr("Cannot check an empty expression")
  }
}

///|
/// Strict (Compile-mode) evaluation: parses, TYPE-CHECKS (stage 4.4.4
/// phase-1 checker), and lowers before delegating to the configured
/// engine — the expr-lang `Compile`-analogue of eval_expr, which stays
/// Eval-mode. Type violations raise expr's compile-mode messages
/// ("invalid operation: + (mismatched types int and string)").
///
/// Registered user functions take part in the check (P2): unknown call
/// targets and calls whose argument count differs from the registered
/// arity are compile-mode errors.
pub fn Engine::eval_expr_checked(
  self : Engine,
  source : String,
  ctx : @ast.Value,
) -> @ast.Value raise EngineError {
  let compiled = self.compile_expr_checked(source, ctx)
  compiled.eval(ctx)
}

///|
/// expr's compile-mode "unknown name" check for data environments:
/// every top-level identifier must resolve to a context key, a
/// registered function/transform/aggregate, or a lexical let binding.
/// Member names (drill-downs) and relative identifiers are exempt.
fn strict_names(
  node : @ast.AstNode,
  ctx : @ast.Value,
  g : @evaluator.Grammar,
  scope : Array[String],
) -> Unit raise EngineError {
  // let bindings: validate the value, then the name is in scope
  if node.node_type is @ast.VariableDeclaratorNode {
    if node.args.length() > 0 {
      strict_names(node.args[0], ctx, g, scope)
    }
    return
  }
  // sequences thread the scope through their items
  if node.node_type is @ast.SequenceNode {
    let s2 = scope.copy()
    for item in node.args {
      if item.node_type is @ast.VariableDeclaratorNode {
        if item.args.length() > 0 {
          strict_names(item.args[0], ctx, g, s2)
        }
        s2.push(item.ident_name)
      } else {
        strict_names(item, ctx, g, s2)
      }
    }
    return
  }
  if node.node_type is @ast.IdentifierNode {
    if node.from is None && !node.relative && node.ident_name != "$env" {
      let name = node.ident_name
      if !in_array(scope, name) && !ctx_has_key(ctx, name) && !pool_has(g, name) {
        raise EngineError::EngineErr("unknown name " + name)
      }
    }
    return
  }
  walk_children(node, ctx, g, scope)
}

///|
fn walk_children(
  node : @ast.AstNode,
  ctx : @ast.Value,
  g : @evaluator.Grammar,
  scope : Array[String],
) -> Unit raise EngineError {
  match node.left {
    Some(l) => strict_names(l, ctx, g, scope)
    None => ()
  }
  match node.right {
    Some(r) => strict_names(r, ctx, g, scope)
    None => ()
  }
  match node.cond_test {
    Some(t) => strict_names(t, ctx, g, scope)
    None => ()
  }
  match node.consequent {
    Some(c) => strict_names(c, ctx, g, scope)
    None => ()
  }
  match node.alternate {
    Some(a) => strict_names(a, ctx, g, scope)
    None => ()
  }
  match node.subject {
    Some(x) => strict_names(x, ctx, g, scope)
    None => ()
  }
  match node.filter_expr {
    Some(x) => strict_names(x, ctx, g, scope)
    None => ()
  }
  match node.from {
    Some(x) => strict_names(x, ctx, g, scope)
    None => ()
  }
  match node.slice_from {
    Some(x) => strict_names(x, ctx, g, scope)
    None => ()
  }
  match node.slice_to {
    Some(x) => strict_names(x, ctx, g, scope)
    None => ()
  }
  for x in node.array_value {
    strict_names(x, ctx, g, scope)
  }
  for kv in node.obj_value {
    let (_, v) = kv
    strict_names(v, ctx, g, scope)
  }
  for x in node.args {
    strict_names(x, ctx, g, scope)
  }
}

///|
fn in_array(xs : Array[String], x : String) -> Bool {
  for v in xs {
    if v == x {
      return true
    }
  }
  false
}

///|
fn ctx_has_key(ctx : @ast.Value, name : String) -> Bool {
  match ctx {
    @ast.ObjectVal(pairs) => {
      for kv in pairs {
        let (k, _) = kv
        if k == name {
          return true
        }
      }
      false
    }
    _ => false
  }
}

///|
fn pool_has(g : @evaluator.Grammar, name : String) -> Bool {
  for entry in g.functions {
    let (n, _) = entry
    if n == name {
      return true
    }
  }
  for entry in g.transforms {
    let (n, _) = entry
    if n == name {
      return true
    }
  }
  @grammar.is_aggregate(name)
}
