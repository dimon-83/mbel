// SPDX-License-Identifier: Apache-2.0
// eKuiper-compatible object builtins.

///|
fn ek_pick_into(
  res : Array[(String, @ast.Value)],
  obj : Array[(String, @ast.Value)],
  key : String,
) -> Array[(String, @ast.Value)] {
  if !key.contains(".") {
    match ek_obj_get(obj, key) {
      Some(v) => ek_obj_set(res, key, v)
      None => res
    }
  } else {
    let parts : Array[String] = []
    for p in key.split(".") {
      parts.push(p.to_string())
    }
    // Walk the source object along the path.
    let mut cur = obj
    let mut found = true
    for i in 0..<(parts.length() - 1) {
      match ek_obj_get(cur, parts[i]) {
        Some(@ast.ObjectVal(inner)) => cur = inner
        _ => {
          found = false
          break
        }
      }
    }
    if !found {
      return res
    }
    match ek_obj_get(cur, parts[parts.length() - 1]) {
      Some(v) => ek_obj_set_path(res, parts, v)
      None => res
    }
  }
}

///|
fn ekuiper_object_functions() -> Array[(String, @evaluator.FnA)] {
  [
    (
      "object",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let keys = ek_array_arg(args, 0, "object")
        let values = ek_array_arg(args, 1, "object")
        if keys.length() != values.length() {
          raise @evaluator.EvalErr("object: argument lengths differ")
        }
        if keys.length() == 0 {
          return @ast.NullVal
        }
        let out : Array[(String, @ast.Value)] = []
        for i in 0..<keys.length() {
          match keys[i] {
            @ast.StrVal(k) => {
              let updated = ek_obj_set(out, k, values[i])
              out.clear()
              for p in updated {
                out.push(p)
              }
            }
            _ =>
              raise @evaluator.EvalErr(
                "object: first argument should be an array of strings",
              )
          }
        }
        @ast.ObjectVal(out)
      },
    ),
    (
      "zip",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let entries = ek_array_arg(args, 0, "zip")
        if entries.length() == 0 {
          return @ast.NullVal
        }
        let out : Array[(String, @ast.Value)] = []
        for entry in entries {
          if ek_is_null(entry) {
            continue
          }
          match entry {
            @ast.ArrayVal(pair) if pair.length() == 2 =>
              match pair[0] {
                @ast.StrVal(k) => {
                  let updated = ek_obj_set(out, k, pair[1])
                  out.clear()
                  for p in updated {
                    out.push(p)
                  }
                }
                _ =>
                  raise @evaluator.EvalErr(
                    "zip: first element in each entry should be a string",
                  )
              }
            _ =>
              raise @evaluator.EvalErr(
                "zip: each entry should be a [key, value] pair",
              )
          }
        }
        @ast.ObjectVal(out)
      },
    ),
    (
      "items",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let pairs = ek_object_arg(args, 0, "items")
        if pairs.length() == 0 {
          return @ast.NullVal
        }
        let out : Array[@ast.Value] = []
        for pair in pairs {
          let entry : Array[@ast.Value] = [@ast.StrVal(pair.0), pair.1]
          out.push(@ast.ArrayVal(entry))
        }
        @ast.ArrayVal(out)
      },
    ),
    (
      "object_construct",
      fn(args) {
        if args.length() % 2 != 0 {
          raise @evaluator.EvalErr(
            "object_construct: the args must be key value pairs",
          )
        }
        let out : Array[(String, @ast.Value)] = []
        let mut i = 0
        while i < args.length() {
          let k = args[i]
          if !ek_is_null(k) {
            let key = match k {
              @ast.StrVal(s) => s
              _ =>
                raise @evaluator.EvalErr(
                  "object_construct: key is not a string",
                )
            }
            let updated = ek_obj_set(out, key, args[i + 1])
            out.clear()
            for p in updated {
              out.push(p)
            }
          }
          i += 2
        }
        @ast.ObjectVal(out)
      },
    ),
    (
      "object_concat",
      fn(args) {
        if args.length() < 2 {
          raise @evaluator.EvalErr(
            "object_concat: expected at least 2 arguments",
          )
        }
        let out : Array[(String, @ast.Value)] = []
        for a in args {
          if ek_is_null(a) {
            continue
          }
          match a {
            @ast.ObjectVal(pairs) =>
              for pair in pairs {
                let updated = ek_obj_set(out, pair.0, pair.1)
                out.clear()
                for p in updated {
                  out.push(p)
                }
              }
            _ =>
              raise @evaluator.EvalErr(
                "object_concat: argument should be an object",
              )
          }
        }
        @ast.ObjectVal(out)
      },
    ),
    (
      "erase",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        if args.length() != 2 {
          raise @evaluator.EvalErr(
            "erase: argument number should be 2, got " +
            args.length().to_string(),
          )
        }
        let pairs = ek_object_arg(args, 0, "erase")
        let keys : Array[String] = []
        match args[1] {
          @ast.StrVal(s) => keys.push(s)
          @ast.ArrayVal(xs) =>
            for x in xs {
              keys.push(ek_to_string(x))
            }
          _ =>
            raise @evaluator.EvalErr(
              "erase: second argument should be a string or an array of strings",
            )
        }
        let out : Array[(String, @ast.Value)] = []
        for pair in pairs {
          let mut drop = false
          for k in keys {
            if pair.0 == k {
              drop = true
              break
            }
          }
          if !drop {
            out.push(pair)
          }
        }
        @ast.ObjectVal(out)
      },
    ),
    (
      "object_pick",
      fn(args) {
        if ek_is_null(ek_arg(args, 0, "object_pick")) {
          return @ast.NullVal
        }
        let pairs = ek_object_arg(args, 0, "object_pick")
        let keys : Array[String] = []
        match ek_arg(args, 1, "object_pick") {
          @ast.StrVal(s) => {
            keys.push(s)
            let mut i = 2
            while i < args.length() {
              match args[i] {
                @ast.StrVal(k) => keys.push(k)
                _ => ()
              }
              i += 1
            }
          }
          @ast.ArrayVal(xs) =>
            for x in xs {
              match x {
                @ast.StrVal(k) => keys.push(k)
                _ => ()
              }
            }
          _ => ()
        }
        let mut out : Array[(String, @ast.Value)] = []
        for k in keys {
          out = ek_pick_into(out, pairs, k)
        }
        @ast.ObjectVal(out)
      },
    ),
    (
      "obj_to_kvpair_array",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let pairs = ek_object_arg(args, 0, "obj_to_kvpair_array")
        let out : Array[@ast.Value] = []
        for pair in pairs {
          out.push(
            @ast.ObjectVal([("key", @ast.StrVal(pair.0)), ("value", pair.1)]),
          )
        }
        @ast.ArrayVal(out)
      },
    ),
    (
      "object_size",
      fn(args) {
        if ek_any_null(args) {
          return @ast.IntVal(0L)
        }
        let pairs = ek_object_arg(args, 0, "object_size")
        @ast.IntVal(pairs.length().to_int64())
      },
    ),
  ]
}
