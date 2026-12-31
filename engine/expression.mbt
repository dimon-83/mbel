// SPDX-License-Identifier: Apache-2.0 AND MIT
// SPDX-FileCopyrightText: 2020 Tom Shawver
// mbel — MoonBit Expression Language
// engine package: Expression type.
//
// Ported from Jexl's lib/Expression.js (TomFrost/Jexl v2.3.0, MIT — see
// THIRD_PARTY_NOTICES.md at the repository root for the upstream
// copyright and license text). An Expression wraps an
// expression string and lazily compiles (tokenize + parse) it against
// the owning Jexl instance's element registry. The compiled AST is
// cached and reused by later evaluations.

///|
/// Which front end compiled an `Expression`. Classic expressions come
/// from `Engine::compile` / `Engine::create_expression` (the legacy
/// dialect); standard expressions come from `Engine::compile_expr`
/// (Eval mode) and `Engine::compile_expr_checked` (Compile mode).
enum ExprDialect {
  Classic
  Standard
  StandardChecked
}

///|
/// A lazily compiled expression string bound to a Jexl instance.
/// Mirrors Jexl's `Expression` class. The same handle also carries
/// expressions compiled once by the standard-dialect front end
/// (`Engine::compile_expr` / `Engine::compile_expr_checked`), so
/// repeated evaluations reuse the parsed AST and, on Vm, the compiled
/// bytecode program.
pub struct Expression {
  engine : Engine
  expr_str : String
  dialect : ExprDialect
  /// Compile-mode env used to check a `StandardChecked` expression
  /// (re-checked if the expression is explicitly recompiled).
  check_ctx : @ast.Value?
  mut compiled : @ast.AstNode?
  mut program : @evaluator.Program?
}

///|
/// Forces compilation of the expression string. Can be called
/// multiple times — useful when the owning instance's grammar
/// changes. Mirrors `Expression.compile`. Standard-dialect expressions
/// re-parse through the standard front end; `StandardChecked` ones
/// re-run the static type/name check against the context they were
/// compiled with. A failed standard-dialect recompile leaves the handle
/// uncompiled (a later `eval` retries and reports the same error);
/// classic compilation keeps its legacy failure behavior.
pub fn Expression::compile(self : Expression) -> Unit raise EngineError {
  self.engine.guard_budget(fn() { self.compile_inner() })
}

///|
/// The parse stage proper, split out so the resource guard wraps exactly
/// this stage (evaluation has its own guard in `Expression::eval`, so a
/// lazy compile failure is counted once, not twice).
fn Expression::compile_inner(self : Expression) -> Unit raise EngineError {
  match self.dialect {
    Classic => self.compile_classic_inner()
    Standard => {
      // A failed recompile must not leave the previous AST/program
      // evaluable: clear the compiled state up front, so a later eval
      // retries compilation and reports the same error instead of
      // silently running stale code.
      self.compiled = None
      self.program = None
      self.compiled = match self.engine.compile_expr_node_eval(self.expr_str) {
        Some(node) => Some(@evaluator.constant_fold(node))
        None => None
      }
    }
    StandardChecked => {
      // Same invalidation rule as the Eval-mode standard path: a
      // failed re-check/parse must not leave stale compiled state.
      self.compiled = None
      self.program = None
      let ctx = match self.check_ctx {
        Some(c) => c
        None => @ast.ObjectVal([])
      }
      self.compiled = match
        self.engine.compile_expr_node_checked(self.expr_str, ctx) {
        Some(node) => Some(@evaluator.constant_fold(node))
        None => None
      }
    }
  }
}

///|
/// Classic/Jexl compile stage (the legacy front end).
fn Expression::compile_classic_inner(
  self : Expression,
) -> Unit raise EngineError {
  // Source-length cap (see expr/parser.mbt parse_limited): the legacy
  // lexer tokenizes the whole input — and a huge string literal is one
  // token — before the node budget applies, so bound lexer memory
  // here. 0 disables the budget, hence the cap.
  let maxn = self.engine.max_nodes
  if maxn > 0 && self.expr_str.length().to_int64() > maxn.to_int64() * 16L {
    raise EngineError::EngineErr(
      "expression is too large (more than " +
      (maxn.to_int64() * 16L).to_string() +
      " characters)",
    )
  }
  let toks = match @lexer.tokenize_with(self.expr_str, self.engine.elements) {
    Ok(t) => t
    Err(msg) => raise EngineError::EngineErr(msg)
  }
  let ast = @parser.parse_with_limits(
    toks,
    self.engine.elements,
    self.engine.max_nodes,
  ) catch {
    @parser.ParseErr(msg) => raise EngineError::EngineErr(msg)
  }
  // Constant-folding pass (expr-style fold): pure literal subtrees
  // are computed at compile time.
  self.compiled = match ast {
    Some(node) => Some(@evaluator.constant_fold(node))
    None => None
  }
  // Grammar may have changed: drop any cached bytecode so the next
  // Vm-mode evaluation recompiles against the new element registry.
  self.program = None
}

///|
/// Evaluates the expression within a context, compiling first if
/// needed. Mirrors Jexl's `Expression.eval`/`evalSync` (identical
/// here — synchronous).
pub fn Expression::eval(
  self : Expression,
  ctx : @ast.Value,
) -> @ast.Value raise EngineError {
  if self.compiled is None {
    self.compile()
  }
  // Evaluation stage only — `compile` above carries its own guard.
  self.engine.guard_budget(fn() { self.eval_compiled(ctx) })
}

///|
/// The evaluation stage proper, split out so the resource guard wraps
/// exactly this stage.
fn Expression::eval_compiled(
  self : Expression,
  ctx : @ast.Value,
) -> @ast.Value raise EngineError {
  let node = match self.compiled {
    Some(n) => n
    None => raise EngineError::EngineErr("Cannot evaluate an empty expression")
  }
  // Engine dispatch: Walk = tree-walk; Vm = compiled program (cached
  // on this Expression across evaluations).
  let result = try {
    match self.engine.engine {
      Walk => {
        let evaluator = @evaluator.new_evaluator_limited(
          self.engine.grammar,
          ctx,
          self.engine.max_depth,
          self.engine.max_steps,
        )
        evaluator.eval(node)
      }
      Vm => {
        if self.program is None {
          self.program = Some(
            @evaluator.compile_program(node, self.engine.grammar),
          )
        }
        @evaluator.run_program(
          self.program.unwrap(),
          self.engine.grammar,
          ctx,
          self.engine.max_depth,
          self.engine.max_steps,
        )
      }
    }
  } catch {
    @evaluator.EvalErr(msg) => raise EngineError::EngineErr(msg)
  }
  result
}

///|
/// Evaluates with an empty context.
pub fn Expression::eval_default(
  self : Expression,
) -> @ast.Value raise EngineError {
  self.eval(@ast.ObjectVal([]))
}
