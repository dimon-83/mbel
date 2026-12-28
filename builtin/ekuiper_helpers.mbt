// SPDX-License-Identifier: Apache-2.0
// eKuiper-compatible pure-function helpers.
//
// These functions back the eKuiper SQL built-in surface added alongside
// the expr-lang builtins. Values follow mbel's model: timestamps are
// int64 nanoseconds (the same unit as date()/now()/duration()), and
// JSON integers map to IntVal. See docs/eKuiper-functions.md for the
// supported subset and documented cuts.

///|
fn ek_is_null(v : @ast.Value) -> Bool {
  match v {
    @ast.NullVal | @ast.UndefVal => true
    _ => false
  }
}

///|
fn ek_any_null(args : Array[@ast.Value]) -> Bool {
  for a in args {
    if ek_is_null(a) {
      return true
    }
  }
  false
}

///|
/// Go fmt.Sprintf("%v", ...) style rendering, used by eKuiper's
/// ToStringAlways and array_join/format helpers.
fn ek_display(v : @ast.Value) -> String {
  match v {
    @ast.NullVal | @ast.UndefVal => ""
    @ast.StrVal(s) => s
    @ast.BytesVal(b) => utf8_decode(b)
    @ast.BoolVal(b) => if b { "true" } else { "false" }
    @ast.IntVal(i) => i.to_string()
    @ast.NumVal(d) => d.to_string()
    @ast.ArrayVal(xs) => {
      let out = StringBuilder::new()
      out.write_string("[")
      for i in 0..<xs.length() {
        if i > 0 {
          out.write_string(" ")
        }
        match xs[i] {
          @ast.NullVal | @ast.UndefVal => out.write_string("<nil>")
          other => out.write_string(ek_display(other))
        }
      }
      out.write_string("]")
      out.to_string()
    }
    @ast.ObjectVal(pairs) => {
      let out = StringBuilder::new()
      out.write_string("map[")
      for i in 0..<pairs.length() {
        if i > 0 {
          out.write_string(" ")
        }
        out.write_string(pairs[i].0)
        out.write_string(":")
        match pairs[i].1 {
          @ast.NullVal | @ast.UndefVal => out.write_string("<nil>")
          other => out.write_string(ek_display(other))
        }
      }
      out.write_string("]")
      out.to_string()
    }
  }
}

///|
/// eKuiper's cast.ToStringAlways: nil -> "", everything else %v.
fn ek_to_string(v : @ast.Value) -> String {
  match v {
    @ast.NullVal | @ast.UndefVal => ""
    @ast.StrVal(s) => s
    @ast.BytesVal(b) => utf8_decode(b)
    other => ek_display(other)
  }
}

///|
fn ek_str_arg(
  args : Array[@ast.Value],
  i : Int32,
  name : String,
) -> String raise @evaluator.EvalError {
  if i >= args.length() {
    raise @evaluator.EvalErr(name + ": missing argument " + i.to_string())
  }
  ek_to_string(args[i])
}

///|
/// Numeric coercion in the eKuiper CONVERT_SAMEKIND sense: only int/float
/// values (no bool or string), because those are rejected by eKuiper's
/// argument validators too.
fn ek_num(v : @ast.Value, name : String) -> Double raise @evaluator.EvalError {
  match v {
    @ast.NumVal(d) => d
    @ast.IntVal(i) => i.to_double()
    _ => raise @evaluator.EvalErr(name + ": expected a number")
  }
}

///|
fn ek_arg(
  args : Array[@ast.Value],
  i : Int32,
  name : String,
) -> @ast.Value raise @evaluator.EvalError {
  if i >= args.length() {
    raise @evaluator.EvalErr(name + ": missing argument " + i.to_string())
  }
  args[i]
}

///|
/// Strict int coercion: IntVal, or a NumVal whose value is an exact
/// in-range integer. Floating-point truncation is only allowed in cast().
fn ek_int(v : @ast.Value, name : String) -> Int64 raise @evaluator.EvalError {
  match v {
    @ast.IntVal(i) => i
    @ast.NumVal(d) => {
      if d.is_nan() || d.is_inf() || d.floor() != d {
        raise @evaluator.EvalErr(name + ": expected an integer")
      }
      if d > 9223372036854775807.0 || d < -9223372036854775808.0 {
        raise @evaluator.EvalErr(name + ": integer out of range")
      }
      d.to_int64()
    }
    _ => raise @evaluator.EvalErr(name + ": expected an integer")
  }
}

///|
fn ek_int_arg(
  args : Array[@ast.Value],
  i : Int32,
  name : String,
) -> Int64 raise @evaluator.EvalError {
  if i >= args.length() {
    raise @evaluator.EvalErr(name + ": missing argument " + i.to_string())
  }
  ek_int(args[i], name)
}

///|
fn ek_array_arg(
  args : Array[@ast.Value],
  i : Int32,
  name : String,
) -> Array[@ast.Value] raise @evaluator.EvalError {
  match ek_arg(args, i, name) {
    @ast.ArrayVal(xs) => xs
    _ => raise @evaluator.EvalErr(name + ": expected an array")
  }
}

///|
fn ek_object_arg(
  args : Array[@ast.Value],
  i : Int32,
  name : String,
) -> Array[(String, @ast.Value)] raise @evaluator.EvalError {
  match ek_arg(args, i, name) {
    @ast.ObjectVal(pairs) => pairs
    _ => raise @evaluator.EvalErr(name + ": expected an object")
  }
}

///|
/// Equality matching eKuiper's changedValueEqual where the value model
/// allows: nil-like values compare equal, IntVal and NumVal stay distinct.
fn ek_equal(a : @ast.Value, b : @ast.Value) -> Bool {
  if ek_is_null(a) && ek_is_null(b) {
    true
  } else if ek_is_null(a) || ek_is_null(b) {
    false
  } else {
    @ast.value_equal(a, b)
  }
}

///|
fn ek_obj_get(pairs : Array[(String, @ast.Value)], key : String) -> @ast.Value? {
  for pair in pairs {
    if pair.0 == key {
      return Some(pair.1)
    }
  }
  None
}

///|
/// Immutable-style object update: replaces an existing key in place or
/// appends a new one, preserving insertion order.
fn ek_obj_set(
  pairs : Array[(String, @ast.Value)],
  key : String,
  value : @ast.Value,
) -> Array[(String, @ast.Value)] {
  let out : Array[(String, @ast.Value)] = []
  let mut found = false
  for pair in pairs {
    if pair.0 == key {
      out.push((key, value))
      found = true
    } else {
      out.push(pair)
    }
  }
  if !found {
    out.push((key, value))
  }
  out
}

///|
/// Inserts a dotted path into an object copy (object_pick's nested form).
fn ek_obj_set_path(
  pairs : Array[(String, @ast.Value)],
  path : Array[String],
  value : @ast.Value,
) -> Array[(String, @ast.Value)] {
  if path.length() == 0 {
    return pairs
  }
  let head = path[0]
  if path.length() == 1 {
    return ek_obj_set(pairs, head, value)
  }
  let tail = path[1:].to_array()
  let child = match ek_obj_get(pairs, head) {
    Some(@ast.ObjectVal(inner)) => inner
    _ => []
  }
  ek_obj_set(pairs, head, @ast.ObjectVal(ek_obj_set_path(child, tail, value)))
}

///|
/// Lowercase hex of raw bytes (MD5/SHA output).
fn ek_hex_bytes(data : Bytes) -> String {
  let digits = "0123456789abcdef"
  let out = StringBuilder::new()
  for i in 0..<data.length() {
    let b = data[i].to_int()
    out.write_char(digits[(b >> 4) & 15].to_int().unsafe_to_char())
    out.write_char(digits[b & 15].to_int().unsafe_to_char())
  }
  out.to_string()
}

///|
fn ek_floor_div(a : Int64, b : Int64) -> Int64 {
  let q = a / b
  let r = a % b
  if r != 0L && (r < 0L) != (b < 0L) {
    q - 1L
  } else {
    q
  }
}

///|
fn ek_floor_mod(a : Int64, b : Int64) -> Int64 {
  a - ek_floor_div(a, b) * b
}

///|
/// Parses a signed integer the way Go's strconv.ParseInt(s, 0, 64) does
/// (0x/0b/0o prefixes, legacy leading-zero octal). Used by cast().
fn ek_parse_int_go(
  s : String,
  name : String,
) -> Int64 raise @evaluator.EvalError {
  if s.length() == 0 {
    raise @evaluator.EvalErr(name + ": invalid integer " + s)
  }
  let chars = s.to_array()
  let mut i = 0
  let mut neg = false
  if chars[0] == '-' {
    neg = true
    i = 1
  } else if chars[0] == '+' {
    i = 1
  }
  let mut base = 10
  if i + 1 < chars.length() && chars[i] == '0' {
    let c = chars[i + 1]
    if c == 'x' || c == 'X' {
      base = 16
      i += 2
    } else if c == 'b' || c == 'B' {
      base = 2
      i += 2
    } else if c == 'o' || c == 'O' {
      base = 8
      i += 2
    } else {
      base = 8
      i += 1
    }
  }
  if i >= chars.length() {
    raise @evaluator.EvalErr(name + ": invalid integer " + s)
  }
  let mut magnitude = 0UL
  for j in i..<chars.length() {
    let v = digit_value(chars[j])
    if v < 0 || v >= base {
      raise @evaluator.EvalErr(name + ": invalid integer " + s)
    }
    let bu = base.to_uint64()
    let vu = v.to_uint64()
    if magnitude > (18446744073709551615UL - vu) / bu {
      raise @evaluator.EvalErr(name + ": integer out of range")
    }
    magnitude = magnitude * bu + vu
  }
  let limit : UInt64 = if neg {
    9223372036854775808UL
  } else {
    9223372036854775807UL
  }
  if magnitude > limit {
    raise @evaluator.EvalErr(name + ": integer out of range")
  }
  let value = magnitude.to_int64()
  if neg {
    // 2^63 negates back to itself; other values negate normally.
    -value
  } else {
    value
  }
}

///|
fn digit_value(c : Char) -> Int32 {
  if c >= '0' && c <= '9' {
    c.to_int() - '0'.to_int()
  } else if c >= 'a' && c <= 'z' {
    c.to_int() - 'a'.to_int() + 10
  } else if c >= 'A' && c <= 'Z' {
    c.to_int() - 'A'.to_int() + 10
  } else {
    -1
  }
}
