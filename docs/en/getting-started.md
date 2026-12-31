# Getting started

This is the mbel counterpart of
mbel evaluates expressions written in the standard dialect (plus a classic dialect (legacy)) in MoonBit, with two interchangeable engines and strict resource
budgets. Evaluation is fully synchronous: `eval` and `evalSync` are the same
operation (a deliberate, documented divergence: evaluation is synchronous only).

## Installation

Add the published module to your MoonBit project:

```text
moon add dimon-83/mbel@0.2.0
```

Import the packages you need:

```moonbit
import {
  "dimon-83/mbel/ast",
  "dimon-83/mbel/engine",
  "dimon-83/mbel/evaluator",
}
```

## Quick start: CLI

The repository ships an expression runner. The expression is argv[1], an
optional JSON context is argv[2], and an optional `vm` engine selector is
argv[3]:

```text
$ moon run cmd/main -- "1 + 2 * 3"
7

$ moon run cmd/main -- "6+x*2>10 ? 'big' : 'small'" '{"x": 3}'
"big"

$ moon run cmd/main -- "age * (3 - 1)" '{"age": 36}'
72

$ moon run cmd/main -- "map(nums, # * 2)" '{"nums": [1, 2, 3, 4, 5]}'
[2,4,6,8,10]

$ moon run cmd/main -- "sum(1..100)"
5050

$ moon run cmd/main -- "reduce(nums, #acc + #, 100)" '{"nums": [1, 2, 3, 4, 5]}'
115

$ moon run cmd/main -- "\"Ünïcode\" matches \"^\\p{L}+$\""
true

$ moon run cmd/main -- "date(\"2024-01-01\") + duration(\"24h\") == date(\"2024-01-02\")"
true

$ moon run cmd/main -- "date(\"2024-01-01T00:00:00+08:00\")"
1704038400000000000

$ moon run cmd/main -- "\"foo\" in {foo: 1}"
true
```

`matches` understands the RE2 surface, including Unicode classes
(`\p{L}`, `\p{Greek}`, `\p{Any}`, `\P{…}`); `date()` takes Go
reference layouts and applies a numeric offset carried by the string;
`in` on a map tests keys.

The CLI parses the classic dialect (legacy) by default; the demo transforms
`dbl`, `first` and `concatWith` are registered, so pipes work:

```text
$ moon run cmd/main -- "5|dbl|dbl"
20
```

## Quick start: library

Create an engine instance, build a context value, and evaluate:

```moonbit
let inst = @engine.new()

// A context is plain data: an object of name -> Value pairs. JSON,
// maps, arrays, strings, numbers, booleans and nil all map directly.
let ctx = @ast.ObjectVal([
  ("user", @ast.ObjectVal([("age", @ast.NumVal(36.0))])),
])

let v = try {
  @engine.Engine::eval_expr(
    inst,
    "user.age > 18 ? 'adult' : 'minor'",
    ctx,
  )
} catch {
  @engine.EngineErr(msg) => abort(msg)
}
// @ast.StrVal("adult")
```

Five evaluation entries plus a check-only entry exist (see [Environment](environment.md));
the `compile_expr*` entries compile once and return a reusable `Expression`:

| Entry | Dialect / mode | Behavior |
|---|---|---|
| `Engine::eval` | classic dialect (legacy) | JS dynamic semantics, locked by the compatibility corpus |
| `Engine::eval_expr` | standard dialect, **Eval mode** | typed runtime semantics, no static checks |
| `Engine::eval_expr_checked` | standard dialect, **Compile mode** | runs the static checker first (type errors, unknown names) |
| `Engine::compile_expr` | standard dialect, **Eval mode**, compile once | parses, lowers, and folds once; returns a reusable `Expression` whose `eval` is equivalent to `eval_expr` |
| `Engine::compile_expr_checked` | standard dialect, **Compile mode**, compile once | static type + name checks run once; returns a reusable `Expression` whose `eval` is equivalent to `eval_expr_checked` (the compile-time `ctx` is only for the check) |
| `Engine::check_expr_checked` | standard dialect, **Compile mode, check only** | same static checks as `eval_expr_checked` without evaluating; runtime-dependent values cannot reject it |

Do not pair `check_expr_checked` with the classic `Engine::compile`: the
checker accepts standard-dialect syntax that classic `compile` rejects
(for example `let n = 2; nums[:n]`), and expressions accepted by both are
checked and run under different dialects. For a reusable checked
expression use `compile_expr_checked`; see the detailed warning in the
README → "Dialects and evaluation modes".

Naming: the **standard dialect** is the modern expression syntax with typed
semantics (spec: the [language definition](language-definition.md)); the
**classic dialect (legacy)** is the v0.2-compatible syntax with JS-style
dynamic semantics — locked, fixes only. Both dialects evaluate on either
execution engine (the walk-tree interpreter or the bytecode VM) with
identical results.

Every entry runs on either engine — `Walk` (reference tree-walk, default)
or `Vm` (bytecode) — with identical results and error messages, and honors
the instance budgets (see [Environment](environment.md) → Budgets):

```moonbit
@engine.Engine::set_engine(inst, Vm)
@engine.Engine::set_limits(inst, 10000, 10000, 1000000) // nodes, depth, steps
```

## Compile once, evaluate many

Compilation is separable from evaluation, and the compile entry point
selects the dialect:

- `Engine::compile(inst, src)` compiles the **classic dialect (legacy)**:
  the v0.2 grammar with JS dynamic semantics.
- `Engine::compile_expr(inst, src)` compiles the **standard dialect** in
  Eval mode (no static checks).
- `Engine::compile_expr_checked(inst, src, ctx)` compiles the **standard
  dialect** in Compile mode: static types and names are checked once, and
  `ctx` is used only for that check — `Expression::eval` takes the
  runtime context and may be given a different one.
- `Expression::eval(ctx)` is the hot path for all of them: it reuses the
  parsed AST and, on Vm, the cached bytecode program.

```moonbit
// Classic dialect (legacy)
let e = @engine.Engine::compile(inst, "user.age * 2") catch {
  @engine.EngineErr(msg) => abort(msg)
}
let r = @engine.Expression::eval(e, ctx) catch {
  @engine.EngineErr(msg) => abort(msg)
}

// Standard dialect, statically checked once: `let` and slices work, and
// the compile-time ctx is only for the check.
let check_ctx = @ast.ObjectVal([
  ("nums", @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L), @ast.IntVal(3L)])),
])
let sc = @engine.Engine::compile_expr_checked(
  inst,
  "let n = 2; sum(nums[:n])",
  check_ctx,
) catch {
  @engine.EngineErr(msg) => abort(msg)
}
let r2 = @engine.Expression::eval(sc, check_ctx) catch {
  @engine.EngineErr(msg) => abort(msg)
}
// r2 == @ast.IntVal(3); repeated eval may pass a different runtime ctx.
```

`Expression` caches the parsed AST (and, in Vm mode, the compiled bytecode)
across evaluations. Calling `Expression::compile` recompiles in the
expression's dialect (a checked standard-dialect handle re-checks against
its compile-time context); if that recompile fails on a standard-dialect
handle, the previous compiled state is dropped and the next `eval` retries
compilation. Evaluation is atomic per call and per instance: an engine
instance is not safe for concurrent mutation, but distinct instances are
fully isolated — see the stability contract in the repository tests.

## Next steps

- [Environment & configuration](environment.md) — contexts, `$env`, budgets.
- [Custom functions](functions.md) — registering functions, transforms, operators.
- [Language definition](language-definition.md) — the standard dialect in mbel.
