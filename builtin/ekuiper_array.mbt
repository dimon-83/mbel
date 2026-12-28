// SPDX-License-Identifier: Apache-2.0
// eKuiper-compatible array builtins (pure functions only; ARRAY_SHUFFLE
// is nondeterministic and omitted, and ARRAY_MAP is limited to the
// builtin function pool).

///|
fn ek_in_values(xs : Array[@ast.Value], v : @ast.Value) -> Bool {
  for x in xs {
    if ek_equal(x, v) {
      return true
    }
  }
  false
}

///|
fn ek_array_max_min(
  args : Array[@ast.Value],
  name : String,
  want_max : Bool,
) -> @ast.Value raise @evaluator.EvalError {
  if ek_any_null(args) {
    return @ast.NullVal
  }
  let xs = ek_array_arg(args, 0, name)
  // Collect the non-null elements.
  let items : Array[@ast.Value] = []
  for x in xs {
    if !ek_is_null(x) {
      items.push(x)
    }
  }
  if items.length() == 0 {
    return @ast.NullVal
  }
  match items[0] {
    @ast.StrVal(_) => {
      let mut best = match items[0] {
        @ast.StrVal(s) => s
        _ => ""
      }
      for x in items {
        match x {
          @ast.StrVal(s) => {
            let c = @evaluator.lex_compare(s, best)
            if (want_max && c > 0) || (!want_max && c < 0) {
              best = s
            }
          }
          _ => raise @evaluator.EvalErr(name + ": found invalid element")
        }
      }
      @ast.StrVal(best)
    }
    @ast.IntVal(_) | @ast.NumVal(_) => {
      let mut all_int = true
      for x in items {
        match x {
          @ast.IntVal(_) => ()
          @ast.NumVal(_) => all_int = false
          _ => raise @evaluator.EvalErr(name + ": found invalid element")
        }
      }
      if all_int {
        let mut best = match items[0] {
          @ast.IntVal(i) => i
          _ => 0L
        }
        for x in items {
          match x {
            @ast.IntVal(i) =>
              if (want_max && i > best) || (!want_max && i < best) {
                best = i
              }
            _ => ()
          }
        }
        return @ast.IntVal(best)
      }
      let mut best = ek_num(items[0], name)
      for x in items {
        let v = ek_num(x, name)
        if (want_max && v > best) || (!want_max && v < best) {
          best = v
        }
      }
      @ast.NumVal(best)
    }
    _ => raise @evaluator.EvalErr(name + ": found invalid element")
  }
}

///|
fn ek_sequence(
  args : Array[@ast.Value],
) -> @ast.Value raise @evaluator.EvalError {
  if ek_any_null(args) {
    return @ast.NullVal
  }
  let start = ek_int(ek_arg(args, 0, "sequence"), "sequence")
  let stop = ek_int(ek_arg(args, 1, "sequence"), "sequence")
  let step = if args.length() >= 3 {
    let s = ek_int(ek_arg(args, 2, "sequence"), "sequence")
    if s == 0L {
      raise @evaluator.EvalErr("sequence: invalid step: should not be zero")
    }
    if start < stop && s < 0L {
      raise @evaluator.EvalErr(
        "sequence: invalid step: should be positive when start is less than stop",
      )
    }
    if start > stop && s > 0L {
      raise @evaluator.EvalErr(
        "sequence: invalid step: should be negative when start is greater than stop",
      )
    }
    s
  } else if start < stop {
    1L
  } else {
    -1L
  }
  let count = (stop - start) / step + 1L
  if count < 0L || count > 1000000L {
    raise @evaluator.EvalErr("sequence: sequence too long")
  }
  let out : Array[@ast.Value] = []
  for i in 0..<count.to_int() {
    out.push(@ast.IntVal(start + i.to_int64() * step))
  }
  @ast.ArrayVal(out)
}

///|
fn ekuiper_array_functions() -> Array[(String, @evaluator.FnA)] {
  [
    (
      "array_create",
      fn(args) {
        let out : Array[@ast.Value] = []
        for a in args {
          if !ek_is_null(a) {
            out.push(a)
          }
        }
        if out.length() == 0 {
          @ast.NullVal
        } else {
          @ast.ArrayVal(out)
        }
      },
    ),
    (
      "array_position",
      fn(args) {
        if ek_any_null(args) {
          return @ast.IntVal(-1L)
        }
        let xs = ek_array_arg(args, 0, "array_position")
        let target = ek_arg(args, 1, "array_position")
        let mut pos = -1L
        for i in 0..<xs.length() {
          if ek_equal(xs[i], target) {
            pos = i.to_int64()
            break
          }
        }
        @ast.IntVal(pos)
      },
    ),
    (
      "array_positions",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let xs = ek_array_arg(args, 0, "array_positions")
        let target = ek_arg(args, 1, "array_positions")
        let out : Array[@ast.Value] = []
        for i in 0..<xs.length() {
          if ek_equal(xs[i], target) {
            out.push(@ast.IntVal(i.to_int64()))
          }
        }
        @ast.ArrayVal(out)
      },
    ),
    (
      "array_last_position",
      fn(args) {
        if ek_any_null(args) {
          return @ast.IntVal(-1L)
        }
        let xs = ek_array_arg(args, 0, "array_last_position")
        let target = ek_arg(args, 1, "array_last_position")
        let mut pos = -1L
        let mut i = xs.length() - 1
        while i >= 0 {
          if ek_equal(xs[i], target) {
            pos = i.to_int64()
            break
          }
          i -= 1
        }
        @ast.IntVal(pos)
      },
    ),
    (
      "array_contains",
      fn(args) {
        if ek_any_null(args) {
          return @ast.BoolVal(false)
        }
        let xs = ek_array_arg(args, 0, "array_contains")
        @ast.BoolVal(ek_in_values(xs, ek_arg(args, 1, "array_contains")))
      },
    ),
    (
      "array_contains_any",
      fn(args) {
        if ek_any_null(args) {
          return @ast.BoolVal(false)
        }
        let a = ek_array_arg(args, 0, "array_contains_any")
        let b = ek_array_arg(args, 1, "array_contains_any")
        let mut found = false
        for x in a {
          if ek_in_values(b, x) {
            found = true
            break
          }
        }
        @ast.BoolVal(found)
      },
    ),
    (
      "array_remove",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let xs = ek_array_arg(args, 0, "array_remove")
        let target = ek_arg(args, 1, "array_remove")
        let out : Array[@ast.Value] = []
        for x in xs {
          if !ek_equal(x, target) {
            out.push(x)
          }
        }
        @ast.ArrayVal(out)
      },
    ),
    (
      "element_at",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        match ek_arg(args, 0, "element_at") {
          @ast.ArrayVal(xs) => {
            let index = ek_int(ek_arg(args, 1, "element_at"), "element_at")
            let n = xs.length().to_int64()
            if index >= n || -index > n {
              raise @evaluator.EvalErr("element_at: index out of range")
            }
            let pos = if index >= 0L { index } else { n + index }
            xs[pos.to_int()]
          }
          @ast.ObjectVal(pairs) => {
            let key = match ek_arg(args, 1, "element_at") {
              @ast.StrVal(s) => s
              _ =>
                raise @evaluator.EvalErr(
                  "element_at: second argument should be string",
                )
            }
            match ek_obj_get(pairs, key) {
              Some(v) => v
              None => @ast.NullVal
            }
          }
          _ =>
            raise @evaluator.EvalErr(
              "element_at: first argument should be array or object",
            )
        }
      },
    ),
    (
      "array_intersect",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let a = ek_array_arg(args, 0, "array_intersect")
        let b = ek_array_arg(args, 1, "array_intersect")
        let remaining : Array[@ast.Value] = []
        for x in a {
          if !ek_in_values(remaining, x) {
            remaining.push(x)
          }
        }
        let out : Array[@ast.Value] = []
        for x in b {
          if ek_in_values(remaining, x) {
            out.push(x)
            // Remove the first equal entry so duplicates in b are dropped.
            let next : Array[@ast.Value] = []
            let mut removed = false
            for y in remaining {
              if !removed && ek_equal(y, x) {
                removed = true
              } else {
                next.push(y)
              }
            }
            remaining.clear()
            for y in next {
              remaining.push(y)
            }
          }
        }
        @ast.ArrayVal(out)
      },
    ),
    (
      "array_union",
      fn(args) {
        let a = if ek_is_null(ek_arg(args, 0, "array_union")) {
          []
        } else {
          ek_array_arg(args, 0, "array_union")
        }
        let b = if ek_is_null(ek_arg(args, 1, "array_union")) {
          []
        } else {
          ek_array_arg(args, 1, "array_union")
        }
        let out : Array[@ast.Value] = []
        for x in a {
          if !ek_in_values(out, x) {
            out.push(x)
          }
        }
        for x in b {
          if !ek_in_values(out, x) {
            out.push(x)
          }
        }
        @ast.ArrayVal(out)
      },
    ),
    (
      "array_except",
      fn(args) {
        if ek_is_null(ek_arg(args, 0, "array_except")) {
          return @ast.NullVal
        }
        let a = ek_array_arg(args, 0, "array_except")
        let b = if ek_is_null(ek_arg(args, 1, "array_except")) {
          []
        } else {
          ek_array_arg(args, 1, "array_except")
        }
        let out : Array[@ast.Value] = []
        for x in a {
          if !ek_in_values(b, x) && !ek_in_values(out, x) {
            out.push(x)
          }
        }
        @ast.ArrayVal(out)
      },
    ),
    ("array_max", fn(args) { ek_array_max_min(args, "array_max", true) }),
    ("array_min", fn(args) { ek_array_max_min(args, "array_min", false) }),
    (
      "array_avg",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let xs = ek_array_arg(args, 0, "array_avg")
        let mut total = 0.0
        let mut count = 0
        for x in xs {
          if ek_is_null(x) {
            continue
          }
          total += ek_num(x, "array_avg")
          count += 1
        }
        if count == 0 {
          @ast.NullVal
        } else {
          @ast.NumVal(total / count.to_double())
        }
      },
    ),
    (
      "array_flatten",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let xs = ek_array_arg(args, 0, "array_flatten")
        let out : Array[@ast.Value] = []
        for x in xs {
          match x {
            @ast.ArrayVal(inner) =>
              for y in inner {
                out.push(y)
              }
            other => out.push(other)
          }
        }
        @ast.ArrayVal(out)
      },
    ),
    (
      "array_distinct",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let xs = ek_array_arg(args, 0, "array_distinct")
        let out : Array[@ast.Value] = []
        for x in xs {
          match x {
            @ast.ArrayVal(_) | @ast.ObjectVal(_) => out.push(x)
            _ => if !ek_in_values(out, x) { out.push(x) }
          }
        }
        @ast.ArrayVal(out)
      },
    ),
    (
      "array_map",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let fname = ek_str_arg(args, 0, "array_map")
        let xs = ek_array_arg(args, 1, "array_map")
        let pool = functions()
        let mut found : @evaluator.FnA? = None
        for pair in pool {
          if pair.0 == fname {
            found = Some(pair.1)
            break
          }
        }
        match found {
          None =>
            raise @evaluator.EvalErr(
              "array_map: unknown built-in function: " + fname,
            )
          Some(f) => {
            let out : Array[@ast.Value] = []
            for x in xs {
              let one : Array[@ast.Value] = [x]
              out.push(f(one))
            }
            @ast.ArrayVal(out)
          }
        }
      },
    ),
    (
      "array_join",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let xs = ek_array_arg(args, 0, "array_join")
        let delimiter = ek_str_arg(args, 1, "array_join")
        let null_repl = if args.length() >= 3 {
          ek_str_arg(args, 2, "array_join")
        } else {
          ""
        }
        let out = StringBuilder::new()
        let mut first = true
        for x in xs {
          let piece = if ek_is_null(x) {
            if null_repl == "" {
              continue
            }
            null_repl
          } else {
            ek_to_string(x)
          }
          if !first {
            out.write_string(delimiter)
          }
          first = false
          out.write_string(piece)
        }
        @ast.StrVal(out.to_string())
      },
    ),
    (
      "array_sort",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let xs = ek_array_arg(args, 0, "array_sort")
        let out = xs.copy()
        out.sort_by(fn(a, b) {
          @evaluator.lex_compare(ek_display(a), ek_display(b))
        })
        @ast.ArrayVal(out)
      },
    ),
    (
      "array_concat",
      fn(args) {
        if args.length() == 0 {
          raise @evaluator.EvalErr("array_concat: at least one argument")
        }
        let out : Array[@ast.Value] = []
        for a in args {
          if ek_is_null(a) {
            continue
          }
          match a {
            @ast.ArrayVal(xs) =>
              for x in xs {
                out.push(x)
              }
            _ =>
              raise @evaluator.EvalErr(
                "array_concat: array elements should be array",
              )
          }
        }
        @ast.ArrayVal(out)
      },
    ),
    (
      "array_repeat",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let value = ek_arg(args, 0, "array_repeat")
        let count = ek_int(ek_arg(args, 1, "array_repeat"), "array_repeat")
        if count < 0L {
          raise @evaluator.EvalErr(
            "array_repeat: count must be greater than or equal to 0",
          )
        }
        if count > 1000000L {
          raise @evaluator.EvalErr("array_repeat: count too large")
        }
        let out : Array[@ast.Value] = []
        for _ in 0..<count.to_int() {
          out.push(value)
        }
        @ast.ArrayVal(out)
      },
    ),
    ("sequence", fn(args) { ek_sequence(args) }),
    (
      "cardinality",
      fn(args) {
        if ek_any_null(args) {
          return @ast.IntVal(0L)
        }
        match ek_arg(args, 0, "cardinality") {
          @ast.ArrayVal(xs) => @ast.IntVal(xs.length().to_int64())
          _ => @ast.IntVal(0L)
        }
      },
    ),
    (
      "array_cardinality",
      fn(args) {
        if ek_any_null(args) {
          return @ast.IntVal(0L)
        }
        let xs = ek_array_arg(args, 0, "array_cardinality")
        let mut count = 0L
        for x in xs {
          if !ek_is_null(x) {
            count += 1L
          }
        }
        @ast.IntVal(count)
      },
    ),
    (
      "kvpair_array_to_obj",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let xs = ek_array_arg(args, 0, "kvpair_array_to_obj")
        let out : Array[(String, @ast.Value)] = []
        for item in xs {
          match item {
            @ast.ObjectVal(pairs) if pairs.length() == 2 => {
              let k = ek_obj_get(pairs, "key")
              let v = ek_obj_get(pairs, "value")
              match (k, v) {
                (Some(@ast.StrVal(key)), Some(value)) => {
                  let updated = ek_obj_set(out, key, value)
                  out.clear()
                  for p in updated {
                    out.push(p)
                  }
                }
                _ =>
                  raise @evaluator.EvalErr(
                    "kvpair_array_to_obj: array item should be key-value pair",
                  )
              }
            }
            _ =>
              raise @evaluator.EvalErr(
                "kvpair_array_to_obj: array item should be key-value pair",
              )
          }
        }
        @ast.ObjectVal(out)
      },
    ),
  ]
}
