// SPDX-License-Identifier: Apache-2.0
// eKuiper-compatible string builtins (pure functions; regexes use the
// shared RE2 translator exposed by evaluator.compile_re2_pattern).

///|
fn ek_utf8_index_of(haystack : String, needle : String) -> Int64 {
  let hay = utf8_encode(haystack)
  let nd = utf8_encode(needle)
  let n = hay.length()
  let m = nd.length()
  if m == 0 {
    return 0L
  }
  if m > n {
    return -1L
  }
  let mut i = 0
  while i + m <= n {
    let mut ok = true
    for j in 0..<m {
      if hay[i + j] != nd[j] {
        ok = false
        break
      }
    }
    if ok {
      return i.to_int64()
    }
    i += 1
  }
  -1L
}

///|
fn ek_trim_start_space(s : String) -> String {
  let chars = s.to_array()
  let mut i = 0
  while i < chars.length() && chars[i].is_whitespace() {
    i += 1
  }
  String::from_array(chars[i:].to_array())
}

///|
fn ek_trim_end_space(s : String) -> String {
  let chars = s.to_array()
  let mut n = chars.length()
  while n > 0 && chars[n - 1].is_whitespace() {
    n -= 1
  }
  String::from_array(chars[:n].to_array())
}

///|
fn ek_utf8_slice(s : String, start : Int32, end : Int32) -> String {
  let bytes = utf8_encode(s)
  let n = bytes.length()
  let mut a = start
  let mut b = end
  if a > n {
    a = n
  }
  if b > n {
    b = n
  }
  if a >= b {
    return ""
  }
  let out : Array[Byte] = []
  for i in a..<b {
    out.push(bytes[i])
  }
  utf8_decode(Bytes::from_array(out))
}

///|
fn ek_map_string(
  args : Array[@ast.Value],
  name : String,
  f : (String) -> String,
) -> @ast.Value raise @evaluator.EvalError {
  if ek_any_null(args) {
    return @ast.NullVal
  }
  let s = ek_str_arg(args, 0, name)
  @ast.StrVal(f(s))
}

///|
/// Expands Go regexp replacement templates ($1, ${name}, $$).
fn ek_expand_replacement(
  m : @string.MatchResult,
  replacement : String,
) -> String {
  let chars = replacement.to_array()
  let n = chars.length()
  let out = StringBuilder::new()
  let mut i = 0
  while i < n {
    let c = chars[i]
    if c != '$' {
      out.write_char(c)
      i += 1
      continue
    }
    i += 1
    if i >= n {
      out.write_char('$')
      break
    }
    let next = chars[i]
    if next == '$' {
      out.write_char('$')
      i += 1
      continue
    }
    if next == '{' {
      i += 1
      let start = i
      while i < n && chars[i] != '}' {
        i += 1
      }
      let name = String::from_array(chars[start:i].to_array())
      if i < n {
        i += 1
      }
      match m.named_group(name) {
        Some(v) => out.write_stringview(v)
        None => ()
      }
      continue
    }
    if next >= '0' && next <= '9' {
      let mut idx = 0
      while i < n && chars[i] >= '0' && chars[i] <= '9' {
        idx = idx * 10 + (chars[i].to_int() - '0'.to_int())
        i += 1
      }
      match m.group(idx) {
        Some(v) => out.write_stringview(v)
        None => ()
      }
      continue
    }
    if (next >= 'a' && next <= 'z') ||
      (next >= 'A' && next <= 'Z') ||
      next == '_' {
      let start = i
      while i < n &&
            (
              (chars[i] >= 'a' && chars[i] <= 'z') ||
              (chars[i] >= 'A' && chars[i] <= 'Z') ||
              (chars[i] >= '0' && chars[i] <= '9') ||
              chars[i] == '_'
            ) {
        i += 1
      }
      let name = String::from_array(chars[start:i].to_array())
      match m.named_group(name) {
        Some(v) => out.write_stringview(v)
        None => ()
      }
      continue
    }
    out.write_char('$')
    out.write_char(next)
    i += 1
  }
  out.to_string()
}

///|
/// Fixed-decimal formatting used by format()/trunc().
fn ek_format_fixed(x : Double, digits : Int32) -> (String, String) {
  let eff = if digits > 18 { 18 } else { digits }
  let negative = x < 0.0
  let ax = if negative { -x } else { x }
  let scale = @math.pow(10.0, eff.to_double())
  let scaled = go_round(ax * scale)
  if scaled.is_nan() || scaled.is_inf() || scaled >= 9.0e18 {
    // Too large for exact rational split; keep the double's own rendering.
    let s = ax.to_string()
    let (int_part, frac_raw) = match s.find(".") {
      Some(pos) => (s[:pos].to_string(), s[pos + 1:].to_string())
      None => (s, "")
    }
    let frac = if eff == 0 {
      ""
    } else {
      let out = StringBuilder::new()
      let mut j = 0
      while j < eff {
        if j < frac_raw.length() {
          out.write_char(frac_raw[j].to_int().unsafe_to_char())
        } else {
          out.write_char('0')
        }
        j += 1
      }
      while j < digits {
        out.write_char('0')
        j += 1
      }
      out.to_string()
    }
    if negative {
      ("-" + int_part, frac)
    } else {
      (int_part, frac)
    }
  } else {
    let mut pow10 = 1L
    for _ in 0..<eff {
      pow10 = pow10 * 10L
    }
    let n = scaled.to_int64()
    let ip = n / pow10
    let fp = n % pow10
    let frac0 = if eff == 0 {
      ""
    } else {
      let raw = fp.to_string()
      let out = StringBuilder::new()
      let mut pad = eff - raw.length()
      while pad > 0 {
        out.write_char('0')
        pad -= 1
      }
      out.write_string(raw)
      let mut j = eff
      while j < digits {
        out.write_char('0')
        j += 1
      }
      out.to_string()
    }
    let int_s = ip.to_string()
    if negative {
      ("-" + int_s, frac0)
    } else {
      (int_s, frac0)
    }
  }
}

///|
/// Locale group/decimal separators for format()'s optional third arg.
/// This is a curated subset of the CLDR separators (the full locale table
/// is a documented cut); every entry groups digits in threes.
fn ek_locale_seps(locale : String) -> (String, String)? {
  match locale {
    "en_US"
    | "en_GB"
    | "en_AU"
    | "en_CA"
    | "en_IN"
    | "en_NZ"
    | "en_PH"
    | "en_ZA"
    | "en_ZW"
    | "ja_JP"
    | "zh_CN"
    | "zh_HK"
    | "zh_TW"
    | "ko_KR"
    | "th_TH"
    | "ms_MY" => Some((",", "."))
    "de_DE"
    | "de_AT"
    | "de_BE"
    | "de_LU"
    | "es_ES"
    | "es_AR"
    | "es_BO"
    | "es_CL"
    | "es_CO"
    | "es_CR"
    | "es_DO"
    | "es_EC"
    | "es_GT"
    | "es_HN"
    | "es_MX"
    | "es_NI"
    | "es_PA"
    | "es_PE"
    | "es_PR"
    | "es_PY"
    | "es_SV"
    | "es_US"
    | "es_UY"
    | "es_VE"
    | "it_CH"
    | "it_IT"
    | "pt_BR"
    | "pt_PT"
    | "nl_BE"
    | "nl_NL"
    | "id_ID"
    | "tr_TR"
    | "vi_VN"
    | "el_GR"
    | "ro_RO"
    | "da_DK" => Some((".", ","))
    "de_CH" | "rm_CH" => Some(("'", "."))
    "fr_BE"
    | "fr_CA"
    | "fr_CH"
    | "fr_FR"
    | "fr_LU"
    | "sv_FI"
    | "sv_SE"
    | "fi_FI"
    | "nb_NO"
    | "no_NO"
    | "pl_PL"
    | "cs_CZ"
    | "sk_SK"
    | "ru_RU"
    | "ru_UA"
    | "uk_UA"
    | "bg_BG"
    | "hr_HR"
    | "hu_HU"
    | "lt_LT"
    | "lv_LV" => Some(("\u{202F}", ","))
    _ => None
  }
}

///|
fn ek_group_digits(int_part : String, sep : String) -> String {
  let negative = int_part.length() > 0 && int_part[0] == '-'
  let digits = if negative { int_part[1:].to_string() } else { int_part }
  let n = digits.length()
  let out = StringBuilder::new()
  if negative {
    out.write_char('-')
  }
  for i in 0..<n {
    if i > 0 && (n - i) % 3 == 0 {
      out.write_string(sep)
    }
    out.write_char(digits[i].to_int().unsafe_to_char())
  }
  out.to_string()
}

///|
fn ekuiper_string_functions() -> Array[(String, @evaluator.FnA)] {
  [
    (
      "endswith",
      fn(args) {
        if ek_any_null(args) {
          return @ast.BoolVal(false)
        }
        @ast.BoolVal(
          ek_str_arg(args, 0, "endswith").has_suffix(
            ek_str_arg(args, 1, "endswith"),
          ),
        )
      },
    ),
    (
      "startswith",
      fn(args) {
        if ek_any_null(args) {
          return @ast.BoolVal(false)
        }
        @ast.BoolVal(
          ek_str_arg(args, 0, "startswith").has_prefix(
            ek_str_arg(args, 1, "startswith"),
          ),
        )
      },
    ),
    (
      "indexof",
      fn(args) {
        if ek_any_null(args) {
          return @ast.IntVal(-1L)
        }
        @ast.IntVal(
          ek_utf8_index_of(
            ek_str_arg(args, 0, "indexof"),
            ek_str_arg(args, 1, "indexof"),
          ),
        )
      },
    ),
    (
      "length",
      fn(args) {
        if ek_any_null(args) {
          return @ast.IntVal(0L)
        }
        match ek_arg(args, 0, "length") {
          @ast.ArrayVal(xs) => @ast.IntVal(xs.length().to_int64())
          @ast.ObjectVal(pairs) => @ast.IntVal(pairs.length().to_int64())
          @ast.BytesVal(b) => @ast.IntVal(b.length().to_int64())
          @ast.StrVal(s) => {
            let mut n = 0
            for _ in s {
              n += 1
            }
            @ast.IntVal(n.to_int64())
          }
          other => {
            let s = ek_to_string(other)
            let mut n = 0
            for _ in s {
              n += 1
            }
            @ast.IntVal(n.to_int64())
          }
        }
      },
    ),
    (
      "lpad",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let s = ek_str_arg(args, 0, "lpad")
        let n = ek_int(ek_arg(args, 1, "lpad"), "lpad")
        if n < 0L {
          raise @evaluator.EvalErr("lpad: pad length must be >= 0")
        }
        if n + s.length().to_int64() > 1000000L {
          raise @evaluator.EvalErr("lpad: pad length too large")
        }
        let out = StringBuilder::new()
        for _ in 0..<n.to_int() {
          out.write_char(' ')
        }
        out.write_string(s)
        @ast.StrVal(out.to_string())
      },
    ),
    (
      "rpad",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let s = ek_str_arg(args, 0, "rpad")
        let n = ek_int(ek_arg(args, 1, "rpad"), "rpad")
        if n < 0L {
          raise @evaluator.EvalErr("rpad: pad length must be >= 0")
        }
        if n + s.length().to_int64() > 1000000L {
          raise @evaluator.EvalErr("rpad: pad length too large")
        }
        let out = StringBuilder::new()
        out.write_string(s)
        for _ in 0..<n.to_int() {
          out.write_char(' ')
        }
        @ast.StrVal(out.to_string())
      },
    ),
    (
      "ltrim",
      fn(args) {
        ek_map_string(args, "ltrim", fn(s) { ek_trim_start_space(s) })
      },
    ),
    (
      "rtrim",
      fn(args) { ek_map_string(args, "rtrim", fn(s) { ek_trim_end_space(s) }) },
    ),
    (
      "numbytes",
      fn(args) {
        if ek_any_null(args) {
          return @ast.IntVal(0L)
        }
        @ast.IntVal(
          utf8_encode(ek_str_arg(args, 0, "numbytes")).length().to_int64(),
        )
      },
    ),
    (
      "regexp_matches",
      fn(args) {
        if ek_any_null(args) {
          return @ast.BoolVal(false)
        }
        let text = ek_str_arg(args, 0, "regexp_matches")
        let pattern = ek_str_arg(args, 1, "regexp_matches")
        let re = @evaluator.compile_re2_pattern(pattern)
        @ast.BoolVal(re.execute(text) is Some(_))
      },
    ),
    (
      "regexp_replace",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let text = ek_str_arg(args, 0, "regexp_replace")
        let pattern = ek_str_arg(args, 1, "regexp_replace")
        let replacement = ek_str_arg(args, 2, "regexp_replace")
        let re = @evaluator.compile_re2_pattern(pattern)
        let out = re.replace_by(text, fn(m) {
          ek_expand_replacement(m, replacement).to_string_view()
        })
        @ast.StrVal(out.to_string())
      },
    ),
    (
      "regexp_substr",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let text = ek_str_arg(args, 0, "regexp_substr")
        let pattern = ek_str_arg(args, 1, "regexp_substr")
        let re = @evaluator.compile_re2_pattern(pattern)
        match re.execute(text) {
          Some(m) => @ast.StrVal(m.content().to_string())
          None => @ast.StrVal("")
        }
      },
    ),
    (
      "substring",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let s = ek_str_arg(args, 0, "substring")
        let start = ek_int(ek_arg(args, 1, "substring"), "substring")
        if start < 0L {
          raise @evaluator.EvalErr("substring: start index must be positive")
        }
        let total = utf8_encode(s).length().to_int64()
        if args.length() > 2 {
          let end = ek_int(ek_arg(args, 2, "substring"), "substring")
          if end < 0L {
            raise @evaluator.EvalErr("substring: end index must be positive")
          }
          if start > end {
            raise @evaluator.EvalErr(
              "substring: start index must be smaller than end index",
            )
          }
          if start > total {
            return @ast.StrVal("")
          }
          @ast.StrVal(
            ek_utf8_slice(
              s,
              start.to_int(),
              (if end > total { total } else { end }).to_int(),
            ),
          )
        } else {
          if start > total {
            return @ast.StrVal("")
          }
          @ast.StrVal(ek_utf8_slice(s, start.to_int(), total.to_int()))
        }
      },
    ),
    (
      "split_value",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let s = ek_str_arg(args, 0, "split_value")
        let sep = ek_str_arg(args, 1, "split_value")
        let idx = ek_int(ek_arg(args, 2, "split_value"), "split_value")
        let parts : Array[String] = []
        if sep == "" {
          for c in s {
            parts.push(c.to_string())
          }
        } else {
          for p in s.split(sep) {
            parts.push(p.to_string())
          }
        }
        let n = parts.length().to_int64()
        let pos = if idx < 0L { n + idx } else { idx }
        if pos < 0L || pos >= n {
          raise @evaluator.EvalErr(
            "split_value: " +
            idx.to_string() +
            " out of index array (size = " +
            n.to_string() +
            ")",
          )
        }
        @ast.StrVal(parts[pos.to_int()])
      },
    ),
    (
      "format",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let x = ek_num(ek_arg(args, 0, "format"), "format")
        let digits = ek_int(ek_arg(args, 1, "format"), "format")
        if digits < 0L {
          raise @evaluator.EvalErr(
            "format: the decimal places must be greater or equal than 0",
          )
        }
        if digits > 1000L {
          raise @evaluator.EvalErr("format: too many decimal places")
        }
        let (group, dec) = if args.length() >= 3 {
          let locale = ek_str_arg(args, 2, "format")
          match ek_locale_seps(locale) {
            Some(seps) => seps
            None =>
              raise @evaluator.EvalErr(
                "format: not support for the specific locale: " + locale,
              )
          }
        } else {
          ("", ".")
        }
        let (int_part, frac_part) = ek_format_fixed(x, digits.to_int())
        let grouped = if group == "" {
          int_part
        } else {
          ek_group_digits(int_part, group)
        }
        if frac_part == "" {
          @ast.StrVal(grouped)
        } else {
          @ast.StrVal(grouped + dec + frac_part)
        }
      },
    ),
  ]
}
