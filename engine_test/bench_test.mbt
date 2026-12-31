// SPDX-License-Identifier: Apache-2.0
// mbel — performance benchmarks (moon test --bench -p engine_test).
// Compile-once/eval-many is the hot path; every bench evaluates the
// full pipeline unless stated otherwise.

///|
fn bench_ctx() -> @ast.Value {
  let items : Array[@ast.Value] = []
  for i in 0..<100 {
    items.push(
      @ast.ObjectVal([
        ("name", @ast.StrVal("item" + i.to_string())),
        ("qty", @ast.NumVal((i % 10).to_double())),
        ("price", @ast.NumVal((i % 7 + 1).to_double())),
      ]),
    )
  }
  @ast.ObjectVal([
    ("x", @ast.NumVal(3.0)),
    (
      "name",
      @ast.ObjectVal([
        ("first", @ast.StrVal("Sterling")),
        ("last", @ast.StrVal("Archer")),
      ]),
    ),
    ("age", @ast.NumVal(36.0)),
    ("items", @ast.ArrayVal(items)),
  ])
}

///|
test "bench compile arithmetic (end-to-end parse+fold)" (it : @bench.T) {
  let inst = @engine.new()
  it.bench(() => {
    let r = @engine.Engine::eval(
      inst,
      "6+x*2>10 ? 'big' : 'small'",
      bench_ctx(),
    ) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench eval identifier chain + filter over 100 items" (it : @bench.T) {
  let inst = @engine.new()
  // Compile once, evaluate repeatedly (the hot path for rules engines).
  let expr_obj = @engine.Engine::compile(inst, "items[.qty > 2].price") catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench eval arithmetic precompiled" (it : @bench.T) {
  let inst = @engine.new()
  let expr_obj = @engine.Engine::compile(inst, "2 + 3 * 4 == 5/6 - 7") catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench eval nested ternary + logic" (it : @bench.T) {
  let inst = @engine.new()
  let expr_obj = @engine.Engine::compile(
    inst, "age > 18 && name.first ?? 'none' ? 'adult' : 'minor'",
  ) catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench string builtins" (it : @bench.T) {
  let inst = @engine.new()
  let expr_obj = @engine.Engine::compile(
    inst, "upper(trim(\"  hello world  \")) + '|' + replace(\"a,b,c\", \",\", \"-\")",
  ) catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench toJSON/fromJSON roundtrip" (it : @bench.T) {
  let inst = @engine.new()
  let expr_obj = @engine.Engine::compile(inst, "fromJSON(toJSON(name))") catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench eval 50-term chain (un-foldable)" (it : @bench.T) {
  let inst = @engine.new()
  let mut big = "x"
  for _ in 0..<50 {
    big = big + "+1"
  }
  let expr_obj = @engine.Engine::compile(inst, big) catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench tokenize only (lexer throughput)" (it : @bench.T) {
  let inst = @engine.new()
  let src = "6+x*2>10 ? 'big' : 'small'"
  it.bench(() => {
    let r = match @lexer.tokenize_with(src, inst.elements) {
      Ok(toks) => toks.length()
      Err(m) => abort(m)
    }
    it.keep(r)
  })
}

///|
test "bench vm arithmetic precompiled" (it : @bench.T) {
  let inst = @engine.new()
  @engine.Engine::set_engine(inst, Vm)
  let expr_obj = @engine.Engine::compile(inst, "2 + 3 * 4 == 5/6 - 7") catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench vm filter over 100 items" (it : @bench.T) {
  let inst = @engine.new()
  @engine.Engine::set_engine(inst, Vm)
  let expr_obj = @engine.Engine::compile(inst, "items[.qty > 2].price") catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench vm nested ternary + logic" (it : @bench.T) {
  let inst = @engine.new()
  @engine.Engine::set_engine(inst, Vm)
  let expr_obj = @engine.Engine::compile(
    inst, "age > 18 && name.first ?? 'none' ? 'adult' : 'minor'",
  ) catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
/// Builds a fresh instance in the given engine mode.
fn bench_inst(vm : Bool) -> @engine.Engine {
  let inst = @engine.new()
  if vm {
    @engine.Engine::set_engine(inst, Vm)
  }
  inst
}

///|
test "bench vm compile arithmetic (end-to-end parse+fold+code)" (it : @bench.T) {
  let inst = bench_inst(true)
  it.bench(() => {
    let r = @engine.Engine::eval(
      inst,
      "6+x*2>10 ? 'big' : 'small'",
      bench_ctx(),
    ) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench vm string builtins" (it : @bench.T) {
  let inst = bench_inst(true)
  let expr_obj = @engine.Engine::compile(
    inst, "upper(trim(\"  hello world  \")) + '|' + replace(\"a,b,c\", \",\", \"-\")",
  ) catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench vm toJSON/fromJSON roundtrip" (it : @bench.T) {
  let inst = bench_inst(true)
  let expr_obj = @engine.Engine::compile(inst, "fromJSON(toJSON(name))") catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench vm 50-term chain (un-foldable)" (it : @bench.T) {
  let inst = bench_inst(true)
  let mut big = "x"
  for _ in 0..<50 {
    big = big + "+1"
  }
  let expr_obj = @engine.Engine::compile(inst, big) catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench walk filter long predicate (100 items)" (it : @bench.T) {
  let inst = bench_inst(false)
  let expr_obj = @engine.Engine::compile(
    inst, "items[.qty > 2 && .price < 7 && .name != \"zz\" && .qty * 2 != 3]",
  ) catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench vm filter long predicate (100 items)" (it : @bench.T) {
  let inst = bench_inst(true)
  let expr_obj = @engine.Engine::compile(
    inst, "items[.qty > 2 && .price < 7 && .name != \"zz\" && .qty * 2 != 3]",
  ) catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench walk aggregate map over 100 items" (it : @bench.T) {
  let inst = bench_inst(false)
  let expr_obj = @engine.Engine::compile(inst, "map(items, .price * 2)") catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench vm aggregate map over 100 items" (it : @bench.T) {
  let inst = bench_inst(true)
  let expr_obj = @engine.Engine::compile(inst, "map(items, .price * 2)") catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench walk aggregate filter+sum over 100 items" (it : @bench.T) {
  let inst = bench_inst(false)
  let expr_obj = @engine.Engine::compile(
    inst, "sum(filter(items, .qty > 2), .price)",
  ) catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench vm aggregate filter+sum over 100 items" (it : @bench.T) {
  let inst = bench_inst(true)
  let expr_obj = @engine.Engine::compile(
    inst, "sum(filter(items, .qty > 2), .price)",
  ) catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

// ---------------------------------------------------------------------------
// mbel-record shape (stage 4.4.x compile_expr / compile_expr_checked).
// Downstream `mbel-record` records carry 60-slot K-line arrays under
// `payload` (closes/highs/lows/vols) plus scalar OHLC fields; the
// expressions below are the real record formulas (let + slice + rolling
// aggregate) and their classic-dialect counterparts. The context is built
// once and reused so these benches isolate expression cost, not ctx build.
// The context is never mutated by evaluation.
// ---------------------------------------------------------------------------

///|
/// One mbel-record context: `payload` holds 60-slot K-line arrays and
/// scalar OHLC fields. See the section header above.
fn bench_record_ctx() -> @ast.Value {
  let closes : Array[@ast.Value] = []
  let highs : Array[@ast.Value] = []
  let lows : Array[@ast.Value] = []
  let vols : Array[@ast.Value] = []
  for i in 0..<60 {
    let base = 100.0 + (i % 11).to_double() + (i / 11).to_double() * 0.25
    closes.push(@ast.NumVal(base))
    highs.push(@ast.NumVal(base + 1.5))
    lows.push(@ast.NumVal(base - 1.25))
    vols.push(@ast.NumVal(1000.0 + (i % 7).to_double() * 37.0))
  }
  @ast.ObjectVal([
    ("code", @ast.StrVal("600519.SH")),
    (
      "payload",
      @ast.ObjectVal([
        ("open", @ast.NumVal(99.0)),
        ("close", @ast.NumVal(100.0)),
        ("high", @ast.NumVal(101.5)),
        ("low", @ast.NumVal(98.75)),
        ("closes", @ast.ArrayVal(closes)),
        ("highs", @ast.ArrayVal(highs)),
        ("lows", @ast.ArrayVal(lows)),
        ("vols", @ast.ArrayVal(vols)),
      ]),
    ),
  ])
}

///|
/// Standard-dialect rolling formula: 20-bar mean of typical price
/// (close+high+low)/3, with `let` bindings and slice windows.
fn bench_std_rolling_src() -> String {
  "let n = 20; let c = payload.closes[:n]; let h = payload.highs[:n]; let l = payload.lows[:n]; (sum(c, #) + sum(h, #) + sum(l, #)) / (3 * n)"
}

///|
test "bench record A1 eval_expr let+slice (parse+eval per record)" (
  it : @bench.T,
) {
  let inst = bench_inst(false)
  let src = "let n = 60; sum(payload.closes[:n], #) / n"
  let ctx = bench_record_ctx()
  it.bench(() => {
    let r = @engine.Engine::eval_expr(inst, src, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench record A2 eval_expr rolling let+slice (parse+eval per record)" (
  it : @bench.T,
) {
  let inst = bench_inst(false)
  let src = bench_std_rolling_src()
  let ctx = bench_record_ctx()
  it.bench(() => {
    let r = @engine.Engine::eval_expr(inst, src, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench record B1 classic compile scalar ratio (precompiled)" (
  it : @bench.T,
) {
  let inst = bench_inst(false)
  let expr_obj = @engine.Engine::compile(inst, "payload.close / payload.high") catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_record_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench record B2 classic compile rolling full-60 (precompiled)" (
  it : @bench.T,
) {
  let inst = bench_inst(false)
  // Classic dialect has no let/slice: the closest analogue sums all 60
  // slots of each array and divides by 3*60 = 180.
  let expr_obj = @engine.Engine::compile(
    inst, "(sum(payload.closes, #) + sum(payload.highs, #) + sum(payload.lows, #)) / 180",
  ) catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_record_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
/// Guards the record bench inputs: the standard let+slice expressions and
/// the classic counterparts must keep evaluating to the same numeric
/// results on both engines, so the benchmarks measure real work.
test "bench record expressions evaluate to expected values (walk+vm)" {
  let ctx = bench_record_ctx()
  let std_cases = [
    ("let n = 60; sum(payload.closes[:n], #) / n", @ast.NumVal(105.3125)),
    (bench_std_rolling_src(), @ast.NumVal(104.74583333333334)),
  ]
  let classic_cases = [
    ("payload.close / payload.high", @ast.NumVal(0.9852216748768473)),
    (
      "(sum(payload.closes, #) + sum(payload.highs, #) + sum(payload.lows, #)) / 180",
      @ast.NumVal(105.39583333333333),
    ),
  ]
  for vm in [false, true] {
    let inst = bench_inst(vm)
    let tag = if vm { "vm" } else { "walk" }
    for c in std_cases {
      let (src, expected) = c
      let r = @engine.Engine::eval_expr(inst, src, ctx) catch {
        @engine.EngineErr(msg) => abort(tag + " eval_expr: " + msg)
      }
      if !@ast.value_equal(r, expected) {
        abort(tag + " eval_expr value mismatch: " + src)
      }
      let compiled = @engine.Engine::compile_expr(inst, src) catch {
        @engine.EngineErr(msg) => abort(tag + " compile_expr: " + msg)
      }
      let rc = @engine.Expression::eval(compiled, ctx) catch {
        @engine.EngineErr(msg) => abort(tag + " compile_expr eval: " + msg)
      }
      if !@ast.value_equal(rc, expected) {
        abort(tag + " compile_expr value mismatch: " + src)
      }
      let checked = @engine.Engine::compile_expr_checked(inst, src, ctx) catch {
        @engine.EngineErr(msg) => abort(tag + " compile_expr_checked: " + msg)
      }
      let rk = @engine.Expression::eval(checked, ctx) catch {
        @engine.EngineErr(msg) =>
          abort(tag + " compile_expr_checked eval: " + msg)
      }
      if !@ast.value_equal(rk, expected) {
        abort(tag + " compile_expr_checked value mismatch: " + src)
      }
    }
    for c in classic_cases {
      let (src, expected) = c
      let expr_obj = @engine.Engine::compile(inst, src) catch {
        @engine.EngineErr(msg) => abort(tag + " classic compile: " + msg)
      }
      let r = @engine.Expression::eval(expr_obj, ctx) catch {
        @engine.EngineErr(msg) => abort(tag + " classic eval: " + msg)
      }
      if !@ast.value_equal(r, expected) {
        abort(tag + " classic value mismatch: " + src)
      }
    }
  }
}

///|
test "bench record C1 compile_expr let+slice (precompiled)" (it : @bench.T) {
  let inst = bench_inst(false)
  let src = "let n = 60; sum(payload.closes[:n], #) / n"
  let expr_obj = @engine.Engine::compile_expr(inst, src) catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_record_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench record C2 compile_expr rolling (precompiled)" (it : @bench.T) {
  let inst = bench_inst(false)
  let expr_obj = @engine.Engine::compile_expr(inst, bench_std_rolling_src()) catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_record_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench record D1 compile_expr_checked let+slice (precompiled)" (
  it : @bench.T,
) {
  let inst = bench_inst(false)
  let src = "let n = 60; sum(payload.closes[:n], #) / n"
  let ctx = bench_record_ctx()
  let expr_obj = @engine.Engine::compile_expr_checked(inst, src, ctx) catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench record D2 compile_expr_checked rolling (precompiled)" (
  it : @bench.T,
) {
  let inst = bench_inst(false)
  let ctx = bench_record_ctx()
  let expr_obj = @engine.Engine::compile_expr_checked(
    inst,
    bench_std_rolling_src(),
    ctx,
  ) catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
/// Standard-dialect counterpart of B1: same scalar-ratio expression, but
/// compiled and evaluated through `compile_expr` — direct classic vs
/// standard comparison of the compiled path.
test "bench record C3 compile_expr scalar ratio (precompiled)" (it : @bench.T) {
  let inst = bench_inst(false)
  let expr_obj = @engine.Engine::compile_expr(
    inst, "payload.close / payload.high",
  ) catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_record_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
/// Compile-only cost of `compile_expr` (parse + lower + fold, no eval):
/// measured per call so the amortisation break-even against A1/A2 is
/// explicit.
test "bench record E1 compile_expr only (compile cost per call)" (it : @bench.T) {
  let inst = bench_inst(false)
  let src = "let n = 60; sum(payload.closes[:n], #) / n"
  it.bench(() => {
    let r = @engine.Engine::compile_expr(inst, src) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
/// Compile-only cost of `compile_expr_checked` (parse + lower + static
/// type/name check + fold, no eval).
test "bench record E2 compile_expr_checked only (compile cost per call)" (
  it : @bench.T,
) {
  let inst = bench_inst(false)
  let src = "let n = 60; sum(payload.closes[:n], #) / n"
  let ctx = bench_record_ctx()
  it.bench(() => {
    let r = @engine.Engine::compile_expr_checked(inst, src, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
/// Compile-only cost of `compile_expr` for the rolling expression, so the
/// A2/C2 break-even uses the matching compile cost (not A1's).
test "bench record E3 compile_expr rolling only (compile cost per call)" (
  it : @bench.T,
) {
  let inst = bench_inst(false)
  let src = bench_std_rolling_src()
  it.bench(() => {
    let r = @engine.Engine::compile_expr(inst, src) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
/// Compile-only cost of `compile_expr_checked` for the rolling expression
/// (static type/name check included), for the A2/D2 break-even.
test "bench record E4 compile_expr_checked rolling only (compile cost per call)" (
  it : @bench.T,
) {
  let inst = bench_inst(false)
  let src = bench_std_rolling_src()
  let ctx = bench_record_ctx()
  it.bench(() => {
    let r = @engine.Engine::compile_expr_checked(inst, src, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

// ---------------------------------------------------------------------------
// mbel-record shape under Vm (downstream `mbel-record` sets the engine to
// Vm; Walk is only the default). Same expressions/context as the Walk
// block above. `-vm` benches run on `bench_inst(true)`. The `E*-vm`
// benches measure the one-time cost of compile + first eval (which is
// where Vm compiles and caches the bytecode program), so the break-even
// against A*-vm is explicit.
// ---------------------------------------------------------------------------

///|
test "bench record A1-vm eval_expr let+slice (parse+eval per record)" (
  it : @bench.T,
) {
  let inst = bench_inst(true)
  let src = "let n = 60; sum(payload.closes[:n], #) / n"
  let ctx = bench_record_ctx()
  it.bench(() => {
    let r = @engine.Engine::eval_expr(inst, src, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench record C1-vm compile_expr let+slice (precompiled)" (it : @bench.T) {
  let inst = bench_inst(true)
  let src = "let n = 60; sum(payload.closes[:n], #) / n"
  let expr_obj = @engine.Engine::compile_expr(inst, src) catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_record_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench record D1-vm compile_expr_checked let+slice (precompiled)" (
  it : @bench.T,
) {
  let inst = bench_inst(true)
  let src = "let n = 60; sum(payload.closes[:n], #) / n"
  let ctx = bench_record_ctx()
  let expr_obj = @engine.Engine::compile_expr_checked(inst, src, ctx) catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
/// One-time cost under Vm: `compile_expr` + the first `eval` (bytecode
/// program compilation included) for the let+slice expression.
test "bench record E1-vm compile_expr+first eval let+slice (one-time cost)" (
  it : @bench.T,
) {
  let inst = bench_inst(true)
  let src = "let n = 60; sum(payload.closes[:n], #) / n"
  let ctx = bench_record_ctx()
  it.bench(() => {
    let expr_obj = @engine.Engine::compile_expr(inst, src) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
/// One-time cost under Vm: `compile_expr_checked` (static check) + the
/// first `eval` (bytecode program compilation included).
test "bench record E2-vm compile_expr_checked+first eval let+slice (one-time cost)" (
  it : @bench.T,
) {
  let inst = bench_inst(true)
  let src = "let n = 60; sum(payload.closes[:n], #) / n"
  let ctx = bench_record_ctx()
  it.bench(() => {
    let expr_obj = @engine.Engine::compile_expr_checked(inst, src, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench record A2-vm eval_expr rolling (parse+eval per record)" (
  it : @bench.T,
) {
  let inst = bench_inst(true)
  let src = bench_std_rolling_src()
  let ctx = bench_record_ctx()
  it.bench(() => {
    let r = @engine.Engine::eval_expr(inst, src, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench record C2-vm compile_expr rolling (precompiled)" (it : @bench.T) {
  let inst = bench_inst(true)
  let expr_obj = @engine.Engine::compile_expr(inst, bench_std_rolling_src()) catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  let ctx = bench_record_ctx()
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
test "bench record D2-vm compile_expr_checked rolling (precompiled)" (
  it : @bench.T,
) {
  let inst = bench_inst(true)
  let ctx = bench_record_ctx()
  let expr_obj = @engine.Engine::compile_expr_checked(
    inst,
    bench_std_rolling_src(),
    ctx,
  ) catch {
    @engine.EngineErr(msg) => abort(msg)
  }
  it.bench(() => {
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
/// One-time cost under Vm for the rolling expression (compile_expr +
/// first eval, bytecode program compilation included).
test "bench record E3-vm compile_expr+first eval rolling (one-time cost)" (
  it : @bench.T,
) {
  let inst = bench_inst(true)
  let src = bench_std_rolling_src()
  let ctx = bench_record_ctx()
  it.bench(() => {
    let expr_obj = @engine.Engine::compile_expr(inst, src) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}

///|
/// One-time cost under Vm for the rolling expression with the static
/// check included (compile_expr_checked + first eval).
test "bench record E4-vm compile_expr_checked+first eval rolling (one-time cost)" (
  it : @bench.T,
) {
  let inst = bench_inst(true)
  let src = bench_std_rolling_src()
  let ctx = bench_record_ctx()
  it.bench(() => {
    let expr_obj = @engine.Engine::compile_expr_checked(inst, src, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    let r = @engine.Expression::eval(expr_obj, ctx) catch {
      @engine.EngineErr(msg) => abort(msg)
    }
    it.keep(r)
  })
}
