// SPDX-License-Identifier: Apache-2.0
// eKuiper-compatible conversion/encoding/misc builtins.

///|
const EK_DECOMPRESS_MAX : Int32 = 16777216

///|
fn ek_parse_float_go(
  s : String,
  name : String,
) -> Double raise @evaluator.EvalError {
  if s.length() == 0 {
    raise @evaluator.EvalErr(name + ": invalid float " + s)
  }
  let lower = s.to_lower()
  match lower {
    "nan" | "+nan" | "-nan" => return 0.0 / 0.0
    "inf" | "+inf" | "infinity" | "+infinity" => return 1.0 / 0.0
    "-inf" | "-infinity" => return -1.0 / 0.0
    _ => ()
  }
  // Split an optional exponent so parse_decimal stays the mantissa parser.
  let chars = s.to_array()
  let n = chars.length()
  let mut epos = -1
  for i in 1..<n {
    if chars[i] == 'e' || chars[i] == 'E' {
      epos = i
      break
    }
  }
  let (mantissa, exp) = if epos >= 0 {
    let exp_str = s[epos + 1:].to_string()
    let ex = match ek_try_parse_int(exp_str) {
      Some(v) => v
      None => raise @evaluator.EvalErr(name + ": invalid float " + s)
    }
    (s[:epos].to_string(), ex)
  } else {
    (s, 0)
  }
  let m = @evaluator.parse_decimal(mantissa)
  if m.is_nan() {
    raise @evaluator.EvalErr(name + ": invalid float " + s)
  }
  if exp == 0 {
    m
  } else {
    m * @math.pow(10.0, exp.to_double())
  }
}

///|
fn ek_cast_int(v : @ast.Value) -> Int64 raise @evaluator.EvalError {
  match v {
    @ast.IntVal(i) => i
    @ast.NumVal(d) => {
      if d.is_nan() || d.is_inf() {
        raise @evaluator.EvalErr("cast: cannot convert NaN/Inf to bigint")
      }
      if d > 9223372036854775807.0 || d < -9223372036854775808.0 {
        raise @evaluator.EvalErr("cast: integer out of range")
      }
      d.to_int64()
    }
    @ast.BoolVal(b) => if b { 1L } else { 0L }
    @ast.StrVal(s) => ek_parse_int_go(s, "cast")
    @ast.NullVal | @ast.UndefVal => 0L
    _ => raise @evaluator.EvalErr("cast: cannot convert value to bigint")
  }
}

///|
fn ek_cast_float(v : @ast.Value) -> Double raise @evaluator.EvalError {
  match v {
    @ast.IntVal(i) => i.to_double()
    @ast.NumVal(d) => d
    @ast.BoolVal(b) => if b { 1.0 } else { 0.0 }
    @ast.StrVal(s) => ek_parse_float_go(s, "cast")
    @ast.NullVal | @ast.UndefVal => 0.0
    _ => raise @evaluator.EvalErr("cast: cannot convert value to float")
  }
}

///|
fn ek_cast_bool(v : @ast.Value) -> Bool raise @evaluator.EvalError {
  match v {
    @ast.BoolVal(b) => b
    @ast.IntVal(i) => i != 0L
    @ast.NumVal(d) => d != 0.0
    @ast.NullVal | @ast.UndefVal => false
    @ast.StrVal(s) =>
      match s {
        "1" | "t" | "T" | "TRUE" | "true" | "True" => true
        "0" | "f" | "F" | "FALSE" | "false" | "False" => false
        _ =>
          raise @evaluator.EvalErr("cast: cannot convert " + s + " to boolean")
      }
    _ => raise @evaluator.EvalErr("cast: cannot convert value to boolean")
  }
}

///|
fn ek_cast_bytea(v : @ast.Value) -> Bytes raise @evaluator.EvalError {
  match v {
    @ast.BytesVal(b) => b
    @ast.StrVal(s) => decode64_bytes(s) catch { _ => utf8_encode(s) }
    _ => raise @evaluator.EvalErr("cast: cannot convert value to bytea")
  }
}

///|
fn ek_hex2dec(s : String) -> Int64 raise @evaluator.EvalError {
  let t = if s.has_prefix("0x") { s[2:].to_string() } else { s }
  if t.length() == 0 {
    raise @evaluator.EvalErr("hex2dec: invalid hexadecimal value: " + s)
  }
  let chars = t.to_array()
  let mut i = 0
  let mut neg = false
  if chars[0] == '-' {
    neg = true
    i = 1
  } else if chars[0] == '+' {
    i = 1
  }
  if i >= chars.length() {
    raise @evaluator.EvalErr("hex2dec: invalid hexadecimal value: " + s)
  }
  let mut magnitude = 0UL
  while i < chars.length() {
    let v = digit_value(chars[i])
    if v < 0 || v >= 16 {
      raise @evaluator.EvalErr("hex2dec: invalid hexadecimal value: " + s)
    }
    if magnitude > (18446744073709551615UL - v.to_uint64()) / 16UL {
      raise @evaluator.EvalErr("hex2dec: hexadecimal value out of range")
    }
    magnitude = magnitude * 16UL + v.to_uint64()
    i += 1
  }
  let limit : UInt64 = if neg {
    9223372036854775808UL
  } else {
    9223372036854775807UL
  }
  if magnitude > limit {
    raise @evaluator.EvalErr("hex2dec: hexadecimal value out of range")
  }
  let value = magnitude.to_int64()
  if neg {
    -value
  } else {
    value
  }
}

///|
fn ek_dec2hex(i : Int64) -> String {
  let mag = if i < 0L { 0UL - i.to_uint64() } else { i.to_uint64() }
  let hex = ek_format_uint64(mag, 16).to_lower()
  if i < 0L {
    "0x-" + hex
  } else {
    "0x" + hex
  }
}

///|
fn ek_compress_input(
  v : @ast.Value,
  name : String,
) -> Bytes raise @evaluator.EvalError {
  match v {
    @ast.StrVal(s) => utf8_encode(s)
    @ast.BytesVal(b) => b
    _ => raise @evaluator.EvalErr(name + ": require string or bytea parameter")
  }
}

///|
fn ek_compress_bytes(
  data : Bytes,
  method : String,
  name : String,
) -> Bytes raise @evaluator.EvalError {
  match method.to_lower() {
    "zlib" => @zlib.compress(data)
    "gzip" => @gzip.compress(data)
    "flate" => @flate.deflate_all(data)
    "zstd" =>
      raise @evaluator.EvalErr(name + ": zstd compression is not supported")
    _ =>
      raise @evaluator.EvalErr(
        name + ": unsupported compression method " + method,
      )
  }
}

///|
fn ek_decompress_bytes(
  data : Bytes,
  method : String,
  name : String,
) -> Bytes raise @evaluator.EvalError {
  match method.to_lower() {
    "zlib" =>
      @zlib.decompress(data, max_output=EK_DECOMPRESS_MAX) catch {
        _ => raise @evaluator.EvalErr(name + ": decompression failed")
      }
    "gzip" =>
      @gzip.decompress(data, max_output=EK_DECOMPRESS_MAX) catch {
        _ => raise @evaluator.EvalErr(name + ": decompression failed")
      }
    "flate" =>
      @flate.inflate_exact(data, max_output=EK_DECOMPRESS_MAX) catch {
        _ => raise @evaluator.EvalErr(name + ": decompression failed")
      }
    "zstd" =>
      raise @evaluator.EvalErr(name + ": zstd decompression is not supported")
    _ =>
      raise @evaluator.EvalErr(
        name + ": unsupported compression method " + method,
      )
  }
}

///|
fn ekuiper_misc_functions() -> Array[(String, @evaluator.FnA)] {
  [
    (
      "cast",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let v = ek_arg(args, 0, "cast")
        let ty = match ek_arg(args, 1, "cast") {
          @ast.StrVal(s) => s
          _ =>
            raise @evaluator.EvalErr(
              "cast: expect string type for type parameter",
            )
        }
        match ty {
          "bigint" => @ast.IntVal(ek_cast_int(v))
          "float" => @ast.NumVal(ek_cast_float(v))
          "string" => @ast.StrVal(ek_to_string(v))
          "boolean" => @ast.BoolVal(ek_cast_bool(v))
          "datetime" => @ast.IntVal(ek_parse_datetime(v, "cast"))
          "bytea" => @ast.BytesVal(ek_cast_bytea(v))
          _ => raise @evaluator.EvalErr("cast: unsupported type " + ty)
        }
      },
    ),
    (
      "encode",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let s = match ek_arg(args, 0, "encode") {
          @ast.StrVal(s) => s
          _ =>
            raise @evaluator.EvalErr("encode: only string type can be encoded")
        }
        let method = ek_str_arg(args, 1, "encode").to_lower()
        if method != "base64" {
          raise @evaluator.EvalErr("encode: only base64 encoding is supported")
        }
        @ast.StrVal(encode64(s))
      },
    ),
    (
      "decode",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let s = match ek_arg(args, 0, "decode") {
          @ast.StrVal(s) => s
          _ =>
            raise @evaluator.EvalErr("decode: only string type can be decoded")
        }
        let method = ek_str_arg(args, 1, "decode").to_lower()
        if method != "base64" {
          raise @evaluator.EvalErr("decode: only base64 decoding is supported")
        }
        @ast.BytesVal(
          decode64_bytes(s) catch {
            @evaluator.EvalErr(msg) =>
              raise @evaluator.EvalErr(
                "decode: fail to decode base64 string: " + msg,
              )
          },
        )
      },
    ),
    (
      "compress",
      fn(args) {
        if ek_is_null(ek_arg(args, 0, "compress")) {
          return @ast.NullVal
        }
        let data = ek_compress_input(ek_arg(args, 0, "compress"), "compress")
        let method = ek_str_arg(args, 1, "compress")
        @ast.BytesVal(ek_compress_bytes(data, method, "compress"))
      },
    ),
    (
      "decompress",
      fn(args) {
        if ek_is_null(ek_arg(args, 0, "decompress")) {
          return @ast.NullVal
        }
        let data = ek_compress_input(
          ek_arg(args, 0, "decompress"),
          "decompress",
        )
        let method = ek_str_arg(args, 1, "decompress")
        @ast.BytesVal(ek_decompress_bytes(data, method, "decompress"))
      },
    ),
    (
      "trunc",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let x = ek_num(ek_arg(args, 0, "trunc"), "trunc")
        let precision = ek_int(ek_arg(args, 1, "trunc"), "trunc")
        let factor = @math.pow(10.0, precision.to_double())
        @ast.NumVal(go_round(x * factor) / factor)
      },
    ),
    (
      "chr",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        match ek_arg(args, 0, "chr") {
          @ast.IntVal(i) => @ast.IntVal(i)
          @ast.NumVal(d) => {
            if d.is_nan() || d.is_inf() {
              raise @evaluator.EvalErr("chr: invalid code point")
            }
            @ast.IntVal(d.to_int64())
          }
          @ast.StrVal(s) => {
            let bytes = utf8_encode(s)
            if bytes.length() > 1 {
              raise @evaluator.EvalErr(
                "chr: parameter length cannot larger than 1",
              )
            }
            if bytes.length() == 0 {
              raise @evaluator.EvalErr("chr: parameter length cannot be zero")
            }
            let chars = s.to_array()
            @ast.IntVal(chars[0].to_int().to_int64())
          }
          _ =>
            raise @evaluator.EvalErr(
              "chr: only bigint, float and string can be converted",
            )
        }
      },
    ),
    (
      "hex2dec",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let s = match ek_arg(args, 0, "hex2dec") {
          @ast.StrVal(s) => s
          _ =>
            raise @evaluator.EvalErr(
              "hex2dec: invalid input type, please input a hex string",
            )
        }
        @ast.IntVal(ek_hex2dec(s))
      },
    ),
    (
      "dec2hex",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let i = ek_int(ek_arg(args, 0, "dec2hex"), "dec2hex")
        @ast.StrVal(ek_dec2hex(i))
      },
    ),
    ("isnull", fn(args) { @ast.BoolVal(ek_is_null(ek_arg(args, 0, "isnull"))) }),
    (
      "coalesce",
      fn(args) {
        if args.length() == 0 {
          raise @evaluator.EvalErr(
            "coalesce: the arguments should be at least one",
          )
        }
        for a in args {
          if !ek_is_null(a) {
            return a
          }
        }
        @ast.NullVal
      },
    ),
  ]
}
