// SPDX-License-Identifier: Apache-2.0
// eKuiper-compatible math builtins (pure functions only; RAND is omitted).

///|
/// Unary math with eKuiper's NaN -> nil rule and nil propagation.
fn ek_math1(
  args : Array[@ast.Value],
  name : String,
  f : (Double) -> Double,
) -> @ast.Value raise @evaluator.EvalError {
  if ek_any_null(args) {
    return @ast.NullVal
  }
  let x = ek_num(ek_arg(args, 0, name), name)
  let r = f(x)
  if r.is_nan() {
    @ast.NullVal
  } else {
    @ast.NumVal(r)
  }
}

///|
/// Unary math that surfaces domain errors instead of nil (ln/sqrt/cot).
fn ek_math1_strict(
  args : Array[@ast.Value],
  name : String,
  f : (Double) -> Double,
  message : String,
) -> @ast.Value raise @evaluator.EvalError {
  if ek_any_null(args) {
    return @ast.NullVal
  }
  let x = ek_num(ek_arg(args, 0, name), name)
  let r = f(x)
  if r.is_nan() {
    raise @evaluator.EvalErr(name + ": " + message)
  }
  @ast.NumVal(r)
}

///|
/// conv(N, from_base, to_base): MySQL-style base conversion with Go's
/// signed/ignore-sign semantics for negative bases.
fn ek_conv(
  str : String,
  from_base0 : Int64,
  to_base0 : Int64,
) -> String? raise @evaluator.EvalError {
  let mut from_base = from_base0
  let mut to_base = to_base0
  let mut signed = false
  let mut ignore_sign = false
  if from_base < 0L {
    from_base = -from_base
    signed = true
  }
  if to_base < 0L {
    to_base = -to_base
    ignore_sign = true
  }
  if from_base > 36L || from_base < 2L || to_base > 36L || to_base < 2L {
    return None
  }
  let s = str.trim_space().to_string()
  // Go's getValidPrefix: longest prefix whose characters are valid digits
  // for the source base (plus a leading sign).
  let chars = s.to_array()
  let mut valid_len = 0
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if c == '+' || c == '-' {
      if i != 0 {
        break
      }
    } else {
      let v = digit_value(c)
      if v < 0 || v >= from_base.to_int() {
        break
      }
      valid_len = i + 1
    }
    i += 1
  }
  let mut t = if valid_len > 1 && chars[0] == '+' {
    s[1:valid_len].to_string()
  } else {
    s[:valid_len].to_string()
  }
  if t.length() == 0 {
    return Some("0")
  }
  let mut negative = false
  if t.length() > 0 && t[0] == '-' {
    negative = true
    t = t[1:].to_string()
  } else if t.length() > 0 && t[0] == '+' {
    t = t[1:].to_string()
  }
  if t.length() == 0 {
    return Some("0")
  }
  // Parse as uint64; Go's ParseUint rejects overflow and malformed digits.
  let digits = t.to_array()
  let mut magnitude = 0UL
  let base_u = from_base.to_uint64()
  for c in digits {
    let v = digit_value(c)
    if v < 0 || v.to_int64() >= from_base {
      raise @evaluator.EvalErr("conv: invalid digit '" + c.to_string() + "'")
    }
    // Overflow check: magnitude > (2^64 - 1 - v) / base
    let vu = v.to_uint64()
    if magnitude > (18446744073709551615UL - vu) / base_u {
      raise @evaluator.EvalErr("conv: integer out of range")
    }
    magnitude = magnitude * base_u + vu
  }
  let max_i64 : UInt64 = 9223372036854775807UL
  let min_mag : UInt64 = 9223372036854775808UL
  if signed {
    if negative && magnitude > min_mag {
      magnitude = min_mag
    }
    if !negative && magnitude > max_i64 {
      magnitude = max_i64
    }
  }
  let mut value = magnitude
  if negative {
    value = 0UL - value
  }
  let is_negative = value.to_int64() < 0L
  if ignore_sign && is_negative {
    value = 0UL - value
  }
  let out = ek_format_uint64(value, to_base.to_int())
  if is_negative && ignore_sign {
    Some("-" + out)
  } else {
    Some(out)
  }
}

///|
fn ek_format_uint64(value : UInt64, base : Int32) -> String {
  let digits = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"
  if value == 0UL {
    return "0"
  }
  let buf : Array[Char] = []
  let mut v = value
  let b = base.to_uint64()
  while v > 0UL {
    let d = (v % b).to_int()
    buf.push(digits[d].to_int().unsafe_to_char())
    v = v / b
  }
  let out = StringBuilder::new()
  let mut i = buf.length() - 1
  while i >= 0 {
    out.write_char(buf[i])
    i -= 1
  }
  out.to_string()
}

///|
fn ekuiper_math_functions() -> Array[(String, @evaluator.FnA)] {
  [
    ("acos", fn(args) { ek_math1(args, "acos", fn(x) { @math.acos(x) }) }),
    ("asin", fn(args) { ek_math1(args, "asin", fn(x) { @math.asin(x) }) }),
    ("atan", fn(args) { ek_math1(args, "atan", fn(x) { @math.atan(x) }) }),
    (
      "atan2",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let y = ek_num(ek_arg(args, 0, "atan2"), "atan2")
        let x = ek_num(ek_arg(args, 1, "atan2"), "atan2")
        let r = @math.atan2(y, x)
        if r.is_nan() {
          @ast.NullVal
        } else {
          @ast.NumVal(r)
        }
      },
    ),
    ("ceiling", fn(args) { ek_math1(args, "ceiling", fn(x) { x.ceil() }) }),
    ("cos", fn(args) { ek_math1(args, "cos", fn(x) { @math.cos(x) }) }),
    ("cosh", fn(args) { ek_math1(args, "cosh", fn(x) { @math.cosh(x) }) }),
    ("exp", fn(args) { ek_math1(args, "exp", fn(x) { @math.exp(x) }) }),
    (
      "ln",
      fn(args) {
        ek_math1_strict(
          args,
          "ln",
          fn(x) { @math.ln(x) },
          "the argument must be a strictly positive number",
        )
      },
    ),
    (
      "log",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        if args.length() > 2 {
          raise @evaluator.EvalErr("log: expect 1 or 2 arguments")
        }
        let a = ek_num(ek_arg(args, 0, "log"), "log")
        let r = if args.length() == 1 {
          @math.log10(a)
        } else {
          let x = ek_num(ek_arg(args, 1, "log"), "log")
          @math.ln(x) / @math.ln(a)
        }
        if r.is_nan() {
          raise @evaluator.EvalErr(
            "log: the argument must be a strictly positive number",
          )
        }
        @ast.NumVal(r)
      },
    ),
    (
      "mod",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let a = ek_num(ek_arg(args, 0, "mod"), "mod")
        let b = ek_num(ek_arg(args, 1, "mod"), "mod")
        @ast.NumVal(@evaluator.remainder(a, b))
      },
    ),
    ("pi", fn(_args) { @ast.NumVal(3.141592653589793) }),
    (
      "power",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let a = ek_num(ek_arg(args, 0, "power"), "power")
        let b = ek_num(ek_arg(args, 1, "power"), "power")
        @ast.NumVal(@math.pow(a, b))
      },
    ),
    (
      "pow",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let a = ek_num(ek_arg(args, 0, "pow"), "pow")
        let b = ek_num(ek_arg(args, 1, "pow"), "pow")
        @ast.NumVal(@math.pow(a, b))
      },
    ),
    (
      "sign",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let x = ek_num(ek_arg(args, 0, "sign"), "sign")
        @ast.IntVal(if x > 0.0 { 1L } else if x < 0.0 { -1L } else { 0L })
      },
    ),
    ("sin", fn(args) { ek_math1(args, "sin", fn(x) { @math.sin(x) }) }),
    ("sinh", fn(args) { ek_math1(args, "sinh", fn(x) { @math.sinh(x) }) }),
    (
      "sqrt",
      fn(args) {
        ek_math1_strict(
          args,
          "sqrt",
          fn(x) { x.sqrt() },
          "the argument must be a positive number",
        )
      },
    ),
    ("tan", fn(args) { ek_math1(args, "tan", fn(x) { @math.tan(x) }) }),
    ("tanh", fn(args) { ek_math1(args, "tanh", fn(x) { @math.tanh(x) }) }),
    (
      "cot",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let x = ek_num(ek_arg(args, 0, "cot"), "cot")
        let r = @math.cos(x) / @math.sin(x)
        if r.is_nan() {
          return @ast.NullVal
        }
        if r.is_inf() {
          raise @evaluator.EvalErr("cot: out-of-range error")
        }
        @ast.NumVal(r)
      },
    ),
    (
      "radians",
      fn(args) {
        ek_math1(args, "radians", fn(x) { x * 3.141592653589793 / 180.0 })
      },
    ),
    (
      "degrees",
      fn(args) {
        ek_math1(args, "degrees", fn(x) { x * 180.0 / 3.141592653589793 })
      },
    ),
    (
      "conv",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let s = ek_to_string(ek_arg(args, 0, "conv"))
        let from = ek_int(ek_arg(args, 1, "conv"), "conv")
        let to = ek_int(ek_arg(args, 2, "conv"), "conv")
        match ek_conv(s, from, to) {
          Some(out) => @ast.StrVal(out)
          None => @ast.NullVal
        }
      },
    ),
  ]
}
