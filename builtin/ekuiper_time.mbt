// SPDX-License-Identifier: Apache-2.0
// eKuiper-compatible datetime builtins.
//
// Timestamps are mbel's int64 nanoseconds since the Unix epoch (UTC), the
// same representation as date()/now()/duration(). The clock-reading
// eKuiper functions (now/cur_date/tstamp/... ) are intentionally not
// added: names like now() already have expr semantics, and reading the
// clock belongs to the host. convert_tz needs timezone-aware datetime
// values, which the mbel value model does not have (documented cut).

///|
priv struct EkDateTime {
  year : Int32
  month : Int32
  day : Int32
  hour : Int32
  minute : Int32
  second : Int32
  nano : Int32
  weekday : Int32
  yday : Int32
}

///|
fn ek_civil_from_days(z : Int64) -> (Int32, Int32, Int32) {
  let zz = z + 719468L
  let era = ek_floor_div(zz, 146097L)
  let doe = zz - era * 146097L
  let yoe = (doe - doe / 1460L + doe / 36524L - doe / 146096L) / 365L
  let y = yoe + era * 400L
  let doy = doe - (365L * yoe + yoe / 4L - yoe / 100L)
  let mp = (5L * doy + 2L) / 153L
  let d = doy - (153L * mp + 2L) / 5L + 1L
  let m = mp + (if mp < 10L { 3L } else { -9L })
  let yy = y + (if m <= 2L { 1L } else { 0L })
  (yy.to_int(), m.to_int(), d.to_int())
}

///|
fn ek_datetime_fields(ns : Int64) -> EkDateTime {
  let secs = ek_floor_div(ns, 1000000000L)
  let nano = (ns - secs * 1000000000L).to_int()
  let days = ek_floor_div(secs, 86400L)
  let sod = secs - days * 86400L
  let (year, month, day) = ek_civil_from_days(days)
  let weekday = ((days + 4L) % 7L + 7L) % 7L
  let yday = days - days_from_civil(year, 1, 1) + 1L
  {
    year,
    month,
    day,
    hour: (sod / 3600L).to_int(),
    minute: (sod % 3600L / 60L).to_int(),
    second: (sod % 60L).to_int(),
    nano,
    weekday: weekday.to_int(),
    yday: yday.to_int(),
  }
}

///|
fn ek_month_names() -> Array[String] {
  [
    "January", "February", "March", "April", "May", "June", "July", "August", "September",
    "October", "November", "December",
  ]
}

///|
fn ek_weekday_names() -> Array[String] {
  ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
}

///|
fn ek_month_abbr() -> Array[String] {
  [
    "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov",
    "Dec",
  ]
}

///|
fn ek_weekday_abbr() -> Array[String] {
  ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
}

///|
fn ek_pad2(n : Int32) -> String {
  if n < 10 {
    "0" + n.to_string()
  } else {
    n.to_string()
  }
}

///|
fn ek_pad4(n : Int32) -> String {
  let s = n.to_string()
  let out = StringBuilder::new()
  let mut pad = 4 - s.length()
  while pad > 0 {
    out.write_char('0')
    pad -= 1
  }
  out.write_string(s)
  out.to_string()
}

///|
fn ek_frac_digits(nano : Int32, count : Int32) -> String {
  let full = ek_pad_to(nano, 9)
  let out = StringBuilder::new()
  let mut i = 0
  while i < count {
    if i < 9 {
      out.write_char(full[i].to_int().unsafe_to_char())
    } else {
      out.write_char('0')
    }
    i += 1
  }
  out.to_string()
}

///|
fn ek_pad_to(n : Int32, width : Int32) -> String {
  let s = n.to_string()
  let out = StringBuilder::new()
  let mut pad = width - s.length()
  while pad > 0 {
    out.write_char('0')
    pad -= 1
  }
  out.write_string(s)
  out.to_string()
}

///|
/// Formats a timestamp with eKuiper's Java-style pattern symbols
/// (the same patterns cast.FormatTime converts to Go layouts).
fn ek_format_time(
  ns : Int64,
  pattern : String,
) -> String raise @evaluator.EvalError {
  let dt = ek_datetime_fields(ns)
  let chars = pattern.to_array()
  let n = chars.length()
  let out = StringBuilder::new()
  let mut i = 0
  let mut quoted = false
  while i < n {
    let c = chars[i]
    if c == '\'' {
      let mut j = i + 1
      while j < n && chars[j] == '\'' {
        j += 1
      }
      let count = j - i
      for _ in 0..<(count / 2) {
        out.write_char('\'')
      }
      if count % 2 != 0 {
        quoted = !quoted
      }
      i = j
      continue
    }
    if quoted {
      out.write_char(c)
      i += 1
      continue
    }
    if c == '\\' {
      if i + 1 >= n {
        raise @evaluator.EvalErr("format_time: invalid time format " + pattern)
      }
      out.write_char(chars[i + 1])
      i += 2
      continue
    }
    let mut count = 1
    while i + count < n && chars[i + count] == c {
      count += 1
    }
    match c {
      'Y' | 'y' =>
        match count {
          4 => {
            out.write_string(ek_pad4(dt.year))
            i += count
          }
          2 => {
            out.write_string(ek_pad2((dt.year % 100 + 100) % 100))
            i += count
          }
          _ =>
            raise @evaluator.EvalErr("format_time: invalid time format for Y/y")
        }
      'G' => {
        out.write_string("AD")
        i += 1
      }
      'M' => {
        match count {
          1 => out.write_string(dt.month.to_string())
          2 => out.write_string(ek_pad2(dt.month))
          3 => out.write_string(ek_month_abbr()[dt.month - 1])
          4 => out.write_string(ek_month_names()[dt.month - 1])
          _ =>
            raise @evaluator.EvalErr("format_time: invalid time format for M")
        }
        i += count
      }
      'd' => {
        if count == 1 {
          out.write_string(dt.day.to_string())
        } else if count == 2 {
          out.write_string(ek_pad2(dt.day))
        } else {
          raise @evaluator.EvalErr("format_time: invalid time format for d")
        }
        i += count
      }
      'E' => {
        if count == 3 {
          out.write_string(ek_weekday_abbr()[dt.weekday])
        } else if count == 4 {
          out.write_string(ek_weekday_names()[dt.weekday])
        } else {
          raise @evaluator.EvalErr("format_time: invalid time format for E")
        }
        i += count
      }
      'H' => {
        if count == 2 {
          out.write_string(ek_pad2(dt.hour))
        } else {
          raise @evaluator.EvalErr(
            "format_time: invalid time format of H, only HH is supported",
          )
        }
        i += count
      }
      'h' => {
        let h12 = if dt.hour % 12 == 0 { 12 } else { dt.hour % 12 }
        if count == 1 {
          out.write_string(h12.to_string())
        } else if count == 2 {
          out.write_string(ek_pad2(h12))
        } else {
          raise @evaluator.EvalErr("format_time: invalid time format for h")
        }
        i += count
      }
      'a' => {
        if dt.hour < 12 {
          out.write_string("AM")
        } else {
          out.write_string("PM")
        }
        i += 1
      }
      'm' => {
        if count == 1 {
          out.write_string(dt.minute.to_string())
        } else if count == 2 {
          out.write_string(ek_pad2(dt.minute))
        } else {
          raise @evaluator.EvalErr("format_time: invalid time format for m")
        }
        i += count
      }
      's' => {
        if count == 1 {
          out.write_string(dt.second.to_string())
        } else if count == 2 {
          out.write_string(ek_pad2(dt.second))
        } else {
          raise @evaluator.EvalErr("format_time: invalid time format for s")
        }
        i += count
      }
      'S' => {
        out.write_char('.')
        out.write_string(ek_frac_digits(dt.nano, count))
        i += count
      }
      'z' => {
        out.write_string("UTC")
        i += 1
      }
      'Z' => {
        out.write_string("+0000")
        i += 1
      }
      'X' => {
        if count == 1 {
          out.write_string("+00")
        } else if count == 2 {
          out.write_string("+0000")
        } else if count == 3 {
          out.write_string("+00:00")
        } else {
          raise @evaluator.EvalErr("format_time: invalid time format for X")
        }
        i += count
      }
      _ => {
        out.write_char(c)
        i += 1
      }
    }
  }
  if quoted {
    raise @evaluator.EvalErr(
      "format_time: invalid time format: unterminated quote",
    )
  }
  out.to_string()
}

///|
fn ek_parse_duration_signed(s : String) -> Int64? {
  let chars = s.to_array()
  let n = chars.length()
  if n == 0 {
    return None
  }
  let mut i = 0
  let mut sign = 1L
  if chars[0] == '-' {
    sign = -1L
    i = 1
  } else if chars[0] == '+' {
    i = 1
  }
  let mut total = 0L
  let mut saw = false
  while i < n {
    let start = i
    let mut saw_digit = false
    let mut saw_dot = false
    while i < n {
      let c = chars[i]
      if c >= '0' && c <= '9' {
        saw_digit = true
        i += 1
      } else if c == '.' && !saw_dot {
        saw_dot = true
        i += 1
      } else {
        break
      }
    }
    if !saw_digit {
      return None
    }
    let num_str = s[start:i].to_string()
    let value = @evaluator.parse_decimal(num_str)
    if value.is_nan() || value.is_inf() {
      return None
    }
    let unit_start = i
    while i < n && !((chars[i] >= '0' && chars[i] <= '9') || chars[i] == '.') {
      i += 1
    }
    let unit = s[unit_start:i].to_string()
    let factor : Int64 = match unit {
      "ns" => 1L
      "us" | "µs" | "μs" => 1000L
      "ms" => 1000000L
      "s" => 1000000000L
      "m" => 60000000000L
      "h" => 3600000000000L
      _ => return None
    }
    let part = (value * factor.to_double()).to_int64()
    total = total + part
    saw = true
  }
  if !saw {
    None
  } else {
    Some(total * sign)
  }
}

///|
fn ek_parse_datetime(
  v : @ast.Value,
  name : String,
) -> Int64 raise @evaluator.EvalError {
  match v {
    @ast.IntVal(i) => i
    @ast.NumVal(d) => {
      if d.is_nan() || d.is_inf() {
        raise @evaluator.EvalErr(name + ": invalid datetime")
      }
      d.to_int64()
    }
    @ast.StrVal(_) | @ast.BytesVal(_) => {
      let s = ek_to_string(v)
      let layouts = [
        "2006-01-02 15:04:05", "2006-01-02T15:04:05Z07:00", "2006-01-02T15:04:05",
        "2006-01-02", "2006-1-2 15:4:5", "2006-1-2", "15:04:05", "02 Jan 06 15:04 MST",
        "Monday, 02-Jan-06 15:04:05 MST", "Mon, 02 Jan 2006 15:04:05 MST",
      ]
      for layout in layouts {
        match go_parse_layout(s, layout, 0) {
          Some(ns) => return ns
          None => ()
        }
      }
      raise @evaluator.EvalErr(name + ": invalid date: " + s)
    }
    _ => raise @evaluator.EvalErr(name + ": invalid datetime argument")
  }
}

///|
fn ek_time_arg(
  args : Array[@ast.Value],
  i : Int32,
  name : String,
) -> Int64 raise @evaluator.EvalError {
  ek_parse_datetime(ek_arg(args, i, name), name)
}

///|
fn ek_time1(
  args : Array[@ast.Value],
  name : String,
  f : (EkDateTime) -> @ast.Value,
) -> @ast.Value raise @evaluator.EvalError {
  if ek_any_null(args) {
    return @ast.NullVal
  }
  let ns = ek_time_arg(args, 0, name)
  f(ek_datetime_fields(ns))
}

///|
fn ekuiper_time_functions() -> Array[(String, @evaluator.FnA)] {
  [
    (
      "format_time",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let ns = ek_time_arg(args, 0, "format_time")
        let pattern = ek_str_arg(args, 1, "format_time")
        @ast.StrVal(ek_format_time(ns, pattern))
      },
    ),
    (
      "date_calc",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let ns = ek_time_arg(args, 0, "date_calc")
        let dur = ek_str_arg(args, 1, "date_calc")
        match ek_parse_duration_signed(dur) {
          Some(delta) =>
            @ast.StrVal(ek_format_time(ns + delta, "yyyy-MM-dd HH:mm:ss"))
          None =>
            raise @evaluator.EvalErr(
              "date_calc: given arguments cannot convert to duration: " + dur,
            )
        }
      },
    ),
    (
      "date_diff",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let a = ek_time_arg(args, 0, "date_diff")
        let b = ek_time_arg(args, 1, "date_diff")
        @ast.IntVal(b - a)
      },
    ),
    (
      "day_name",
      fn(args) {
        ek_time1(args, "day_name", fn(dt) {
          @ast.StrVal(ek_weekday_names()[dt.weekday])
        })
      },
    ),
    (
      "day_of_month",
      fn(args) {
        ek_time1(args, "day_of_month", fn(dt) { @ast.IntVal(dt.day.to_int64()) })
      },
    ),
    (
      "day",
      fn(args) {
        ek_time1(args, "day", fn(dt) { @ast.IntVal(dt.day.to_int64()) })
      },
    ),
    (
      "day_of_week",
      fn(args) {
        ek_time1(args, "day_of_week", fn(dt) {
          @ast.IntVal(dt.weekday.to_int64())
        })
      },
    ),
    (
      "day_of_year",
      fn(args) {
        ek_time1(args, "day_of_year", fn(dt) { @ast.IntVal(dt.yday.to_int64()) })
      },
    ),
    (
      "from_days",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let days = ek_int(ek_arg(args, 0, "from_days"), "from_days")
        if days == 0L {
          return @ast.NullVal
        }
        let ns = (days - 1L) * 86400L * 1000000000L
        @ast.StrVal(ek_format_time(ns, "yyyy-MM-dd"))
      },
    ),
    (
      "from_unix_time",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let seconds = ek_int(
          ek_arg(args, 0, "from_unix_time"),
          "from_unix_time",
        )
        if seconds == 0L {
          return @ast.NullVal
        }
        let ns = seconds * 1000000000L
        @ast.StrVal(ek_format_time(ns, "yyyy-MM-dd HH:mm:ss"))
      },
    ),
    (
      "hour",
      fn(args) {
        ek_time1(args, "hour", fn(dt) { @ast.IntVal(dt.hour.to_int64()) })
      },
    ),
    (
      "last_day",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let ns = ek_time_arg(args, 0, "last_day")
        let dt = ek_datetime_fields(ns)
        let last = days_from_civil(
          dt.year,
          dt.month,
          days_in_month(dt.year, dt.month),
        )
        @ast.StrVal(ek_format_time(last * 86400L * 1000000000L, "yyyy-MM-dd"))
      },
    ),
    (
      "microsecond",
      fn(args) {
        ek_time1(args, "microsecond", fn(dt) {
          @ast.IntVal((dt.nano / 1000).to_int64())
        })
      },
    ),
    (
      "minute",
      fn(args) {
        ek_time1(args, "minute", fn(dt) { @ast.IntVal(dt.minute.to_int64()) })
      },
    ),
    (
      "month",
      fn(args) {
        ek_time1(args, "month", fn(dt) { @ast.IntVal(dt.month.to_int64()) })
      },
    ),
    (
      "month_name",
      fn(args) {
        ek_time1(args, "month_name", fn(dt) {
          @ast.StrVal(ek_month_names()[dt.month - 1])
        })
      },
    ),
    (
      "second",
      fn(args) {
        ek_time1(args, "second", fn(dt) { @ast.IntVal(dt.second.to_int64()) })
      },
    ),
    (
      "to_seconds",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        let ns = ek_time_arg(args, 0, "to_seconds")
        @ast.IntVal(ek_floor_div(ns, 1000000000L))
      },
    ),
  ]
}
