// SPDX-License-Identifier: Apache-2.0
// eKuiper-compatible JSON builtins + a JSONPath subset (keys, indices,
// wildcards, recursive descent, slices, unions and comparison filters).

///|
priv enum JpToken {
  JpStr(String)
  JpIdx(Int32)
}

///|
fn ek_json_value(
  v : @ast.Value,
  name : String,
) -> @ast.Value raise @evaluator.EvalError {
  match v {
    @ast.ObjectVal(_) | @ast.ArrayVal(_) => v
    @ast.StrVal(s) => {
      let j = @json.parse(s) catch {
        _ =>
          raise @evaluator.EvalErr(name + ": data is not a valid json string")
      }
      json_to_value(j)
    }
    @ast.BytesVal(b) => {
      let s = utf8_decode(b)
      let j = @json.parse(s) catch {
        _ =>
          raise @evaluator.EvalErr(name + ": data is not a valid json string")
      }
      json_to_value(j)
    }
    _ => raise @evaluator.EvalErr(name + ": invalid data for jsonpath")
  }
}

///|
fn ek_jp_children(v : @ast.Value) -> Array[@ast.Value] {
  let out : Array[@ast.Value] = []
  match v {
    @ast.ArrayVal(xs) =>
      for x in xs {
        out.push(x)
      }
    @ast.ObjectVal(pairs) =>
      for pair in pairs {
        out.push(pair.1)
      }
    _ => ()
  }
  out
}

///|
fn ek_jp_collect_desc(
  v : @ast.Value,
  depth : Int32,
  out : Array[@ast.Value],
) -> Unit raise @evaluator.EvalError {
  if depth > 1024 {
    raise @evaluator.EvalErr("jsonpath: value nesting too deep")
  }
  out.push(v)
  match v {
    @ast.ArrayVal(xs) =>
      for x in xs {
        ek_jp_collect_desc(x, depth + 1, out)
      }
    @ast.ObjectVal(pairs) =>
      for pair in pairs {
        ek_jp_collect_desc(pair.1, depth + 1, out)
      }
    _ => ()
  }
}

///|
fn ek_jp_apply_key(
  cands : Array[@ast.Value],
  key : String,
  multi : Bool,
) -> Array[@ast.Value] raise @evaluator.EvalError {
  let out : Array[@ast.Value] = []
  for c in cands {
    match c {
      @ast.ObjectVal(pairs) =>
        match ek_obj_get(pairs, key) {
          Some(v) => out.push(v)
          None =>
            if !multi {
              raise @evaluator.EvalErr("jsonpath: unknown key " + key)
            }
        }
      _ =>
        if !multi {
          raise @evaluator.EvalErr(
            "jsonpath: cannot select key " + key + " on a non-object",
          )
        }
    }
  }
  out
}

///|
fn ek_jp_apply_index(
  cands : Array[@ast.Value],
  idx : Int32,
  multi : Bool,
) -> Array[@ast.Value] raise @evaluator.EvalError {
  let out : Array[@ast.Value] = []
  for c in cands {
    match c {
      @ast.ArrayVal(xs) => {
        let n = xs.length()
        let p = if idx < 0 { n + idx } else { idx }
        if p >= 0 && p < n {
          out.push(xs[p])
        } else if !multi {
          out.push(@ast.NullVal)
        }
      }
      _ =>
        if !multi {
          raise @evaluator.EvalErr(
            "jsonpath: cannot select an index on a non-array",
          )
        }
    }
  }
  out
}

///|
fn ek_jp_apply_token(
  cands : Array[@ast.Value],
  tok : JpToken,
  multi : Bool,
) -> Array[@ast.Value] raise @evaluator.EvalError {
  match tok {
    JpStr(s) => ek_jp_apply_key(cands, s, multi)
    JpIdx(i) => ek_jp_apply_index(cands, i, multi)
  }
}

///|
fn ek_jp_wildcard(cands : Array[@ast.Value]) -> Array[@ast.Value] {
  let out : Array[@ast.Value] = []
  for c in cands {
    for x in ek_jp_children(c) {
      out.push(x)
    }
  }
  out
}

///|
fn ek_jp_slice_one(
  xs : Array[@ast.Value],
  min0 : Int32,
  max0 : Int32,
  step : Int32,
) -> Array[@ast.Value] {
  let out : Array[@ast.Value] = []
  let n = xs.length()
  let mut min = min0
  let mut max = max0
  if min < 0 {
    min = n + min
    if min < 0 {
      min = 0
    }
  } else if min > n {
    min = n
  }
  if max < 0 {
    max = n + max
    if max < 0 {
      max = 0
    }
  } else if max > n {
    max = n
  }
  if min > max {
    return out
  }
  let st = if step == 0 { 1 } else { step }
  if st > 0 {
    let mut i = min
    while i < max {
      out.push(xs[i])
      i += st
    }
  } else {
    let mut i = max - 1
    while i >= min {
      out.push(xs[i])
      i += st
    }
  }
  out
}

///|
fn ek_jp_apply_slice(
  cands : Array[@ast.Value],
  min0 : Int32,
  max0 : Int32,
  step : Int32,
) -> Array[@ast.Value] {
  let out : Array[@ast.Value] = []
  for c in cands {
    match c {
      @ast.ArrayVal(xs) =>
        for x in ek_jp_slice_one(xs, min0, max0, step) {
          out.push(x)
        }
      _ => ()
    }
  }
  out
}

///|
fn ek_jp_trim_space(s : String) -> String {
  s.trim_space().to_string()
}

///|
fn ek_jp_split_top(s : String, sep : Char) -> Array[String] {
  let chars = s.to_array()
  let out : Array[String] = []
  let mut cur = StringBuilder::new()
  let mut quote = '\u{0}'
  for c in chars {
    if quote != '\u{0}' {
      cur.write_char(c)
      if c == quote {
        quote = '\u{0}'
      }
    } else if c == '\'' || c == '"' {
      quote = c
      cur.write_char(c)
    } else if c == sep {
      out.push(cur.to_string())
      cur = StringBuilder::new()
    } else {
      cur.write_char(c)
    }
  }
  out.push(cur.to_string())
  out
}

///|
fn ek_jp_parse_token(s : String) -> JpToken? {
  let t = ek_jp_trim_space(s)
  if t.length() == 0 {
    return None
  }
  let c = t[0].to_int().unsafe_to_char()
  if c == '\'' || c == '"' {
    if t.length() < 2 || t[t.length() - 1].to_int().unsafe_to_char() != c {
      return None
    }
    Some(JpStr(t[1:t.length() - 1].to_string()))
  } else {
    match ek_try_parse_int(t) {
      Some(i) => Some(JpIdx(i))
      None => Some(JpStr(t))
    }
  }
}

///|
fn ek_try_parse_int(s : String) -> Int32? {
  let chars = s.to_array()
  let n = chars.length()
  if n == 0 {
    return None
  }
  let mut i = 0
  let mut neg = false
  if chars[0] == '-' {
    neg = true
    i = 1
  } else if chars[0] == '+' {
    i = 1
  }
  if i >= n {
    return None
  }
  let mut v = 0
  while i < n {
    let c = chars[i]
    if c < '0' || c > '9' {
      return None
    }
    v = v * 10 + (c.to_int() - '0'.to_int())
    i += 1
  }
  Some(if neg { -v } else { v })
}

// --- JSONPath filter expressions --------------------------------------

///|
priv struct JpFilter {
  src : Array[Char]
  mut pos : Int32
  root : @ast.Value
  cur : @ast.Value
}

///|
fn jpf_skip(f : JpFilter) -> Unit {
  while f.pos < f.src.length() {
    let c = f.src[f.pos]
    if c == ' ' || c == '\t' || c == '\n' || c == '\r' {
      f.pos += 1
    } else {
      break
    }
  }
}

///|
fn jpf_peek(f : JpFilter) -> Char {
  if f.pos < f.src.length() {
    f.src[f.pos]
  } else {
    '\u{0}'
  }
}

///|
fn jpf_starts(f : JpFilter, s : String) -> Bool {
  let t = s.to_array()
  if f.pos + t.length() > f.src.length() {
    return false
  }
  for i in 0..<t.length() {
    if f.src[f.pos + i] != t[i] {
      return false
    }
  }
  true
}

///|
fn jpf_value_nav(base : @ast.Value, path : String) -> @ast.Value {
  let chars = path.to_array()
  let n = chars.length()
  let mut i = 0
  let mut cur = base
  while i < n {
    let c = chars[i]
    if c == '.' {
      i += 1
      let start = i
      while i < n && chars[i] != '.' && chars[i] != '[' {
        i += 1
      }
      let key = String::from_array(chars[start:i].to_array())
      match cur {
        @ast.ObjectVal(pairs) =>
          match ek_obj_get(pairs, key) {
            Some(v) => cur = v
            None => return @ast.NullVal
          }
        _ => return @ast.NullVal
      }
    } else if c == '[' {
      let mut j = i + 1
      while j < n && chars[j] != ']' {
        j += 1
      }
      let inner = String::from_array(chars[i + 1:j].to_array())
      match ek_jp_parse_token(inner) {
        Some(JpStr(key)) =>
          match cur {
            @ast.ObjectVal(pairs) =>
              match ek_obj_get(pairs, key) {
                Some(v) => cur = v
                None => return @ast.NullVal
              }
            _ => return @ast.NullVal
          }
        Some(JpIdx(idx)) =>
          match cur {
            @ast.ArrayVal(xs) => {
              let p = if idx < 0 { xs.length() + idx } else { idx }
              if p >= 0 && p < xs.length() {
                cur = xs[p]
              } else {
                return @ast.NullVal
              }
            }
            _ => return @ast.NullVal
          }
        None => return @ast.NullVal
      }
      i = j + 1
    } else {
      i += 1
    }
  }
  cur
}

///|
fn jpf_parse_value(f : JpFilter) -> @ast.Value raise @evaluator.EvalError {
  jpf_skip(f)
  let c = jpf_peek(f)
  if c == '@' || c == '$' {
    f.pos += 1
    let start = f.pos
    while f.pos < f.src.length() {
      let ch = f.src[f.pos]
      if ch == ' ' ||
        ch == '\t' ||
        ch == '\n' ||
        ch == '\r' ||
        ch == ')' ||
        ch == ']' ||
        ch == '=' ||
        ch == '!' ||
        ch == '<' ||
        ch == '>' ||
        ch == '&' ||
        ch == '|' {
        break
      }
      f.pos += 1
    }
    let path = String::from_array(f.src[start:f.pos].to_array())
    let base = if c == '@' { f.cur } else { f.root }
    jpf_value_nav(base, path)
  } else if c == '\'' || c == '"' {
    f.pos += 1
    let out = StringBuilder::new()
    while f.pos < f.src.length() {
      let ch = f.src[f.pos]
      f.pos += 1
      if ch == c {
        break
      }
      if ch == '\\' && f.pos < f.src.length() {
        out.write_char(f.src[f.pos])
        f.pos += 1
      } else {
        out.write_char(ch)
      }
    }
    @ast.StrVal(out.to_string())
  } else if c == '-' || (c >= '0' && c <= '9') {
    let start = f.pos
    if c == '-' {
      f.pos += 1
    }
    let mut is_float = false
    while f.pos < f.src.length() {
      let ch = f.src[f.pos]
      if ch >= '0' && ch <= '9' {
        f.pos += 1
      } else if ch == '.' {
        is_float = true
        f.pos += 1
      } else {
        break
      }
    }
    let s = String::from_array(f.src[start:f.pos].to_array())
    let d = @evaluator.parse_decimal(s)
    if is_float {
      @ast.NumVal(d)
    } else if d.is_nan() {
      raise @evaluator.EvalErr("jsonpath: invalid number " + s)
    } else {
      @ast.IntVal(d.to_int64())
    }
  } else if jpf_starts(f, "true") {
    f.pos += 4
    @ast.BoolVal(true)
  } else if jpf_starts(f, "false") {
    f.pos += 5
    @ast.BoolVal(false)
  } else if jpf_starts(f, "null") {
    f.pos += 4
    @ast.NullVal
  } else {
    raise @evaluator.EvalErr("jsonpath: invalid filter expression")
  }
}

///|
fn jpf_num(v : @ast.Value) -> Double? {
  match v {
    @ast.IntVal(i) => Some(i.to_double())
    @ast.NumVal(d) => Some(d)
    _ => None
  }
}

///|
fn jpf_compare(op : String, a : @ast.Value, b : @ast.Value) -> Bool {
  let eq = ek_equal(a, b)
  match op {
    "==" =>
      match (jpf_num(a), jpf_num(b)) {
        (Some(x), Some(y)) => x == y
        _ => eq
      }
    "!=" => {
      let same = match (jpf_num(a), jpf_num(b)) {
        (Some(x), Some(y)) => x == y
        _ => eq
      }
      !same
    }
    _ => {
      let c = match (jpf_num(a), jpf_num(b)) {
        (Some(x), Some(y)) => if x < y { -1 } else if x > y { 1 } else { 0 }
        _ =>
          match (a, b) {
            (@ast.StrVal(x), @ast.StrVal(y)) => @evaluator.lex_compare(x, y)
            _ => 2
          }
      }
      if c == 2 {
        false
      } else if op == "<" {
        c < 0
      } else if op == "<=" {
        c <= 0
      } else if op == ">" {
        c > 0
      } else {
        c >= 0
      }
    }
  }
}

///|
fn jpf_parse_comparison(f : JpFilter) -> Bool raise @evaluator.EvalError {
  let left = jpf_parse_value(f)
  jpf_skip(f)
  let ops = ["==", "!=", "<=", ">=", "<", ">"]
  for op in ops {
    if jpf_starts(f, op) {
      let t = op.to_array()
      f.pos += t.length()
      let right = jpf_parse_value(f)
      return jpf_compare(op, left, right)
    }
  }
  @evaluator.truthy(left)
}

///|
fn jpf_parse_term(f : JpFilter) -> Bool raise @evaluator.EvalError {
  jpf_skip(f)
  if jpf_peek(f) == '(' {
    f.pos += 1
    let v = jpf_parse_or(f)
    jpf_skip(f)
    if jpf_peek(f) == ')' {
      f.pos += 1
    }
    v
  } else {
    jpf_parse_comparison(f)
  }
}

///|
fn jpf_parse_unary(f : JpFilter) -> Bool raise @evaluator.EvalError {
  jpf_skip(f)
  if jpf_peek(f) == '!' && !jpf_starts(f, "!=") {
    f.pos += 1
    !jpf_parse_unary(f)
  } else {
    jpf_parse_term(f)
  }
}

///|
fn jpf_parse_and(f : JpFilter) -> Bool raise @evaluator.EvalError {
  let mut v = jpf_parse_unary(f)
  while true {
    jpf_skip(f)
    if jpf_starts(f, "&&") {
      f.pos += 2
      let r = jpf_parse_unary(f)
      v = v && r
    } else {
      break
    }
  }
  v
}

///|
fn jpf_parse_or(f : JpFilter) -> Bool raise @evaluator.EvalError {
  let mut v = jpf_parse_and(f)
  while true {
    jpf_skip(f)
    if jpf_starts(f, "||") {
      f.pos += 2
      let r = jpf_parse_and(f)
      v = v || r
    } else {
      break
    }
  }
  v
}

///|
fn ek_jp_filter_match(
  expr : String,
  root : @ast.Value,
  cur : @ast.Value,
) -> Bool raise @evaluator.EvalError {
  let f = { src: expr.to_array(), pos: 0, root, cur, }
  let v = jpf_parse_or(f)
  // A trailing unparsed token means the filter was malformed; treat as no
  // match (gval's filter silently drops evaluation errors too).
  jpf_skip(f)
  if f.pos < f.src.length() {
    return false
  }
  v
}

///|
fn ek_jp_apply_filter(
  cands : Array[@ast.Value],
  expr : String,
  root : @ast.Value,
) -> Array[@ast.Value] {
  let out : Array[@ast.Value] = []
  for c in cands {
    for child in ek_jp_children(c) {
      let keep = ek_jp_filter_match(expr, root, child) catch { _ => false }
      if keep {
        out.push(child)
      }
    }
  }
  out
}

///|
fn ek_jp_find_bracket(chars : Array[Char], start : Int32) -> Int32? {
  let n = chars.length()
  let mut i = start
  let mut depth = 0
  let mut quote = '\u{0}'
  while i < n {
    let c = chars[i]
    if quote != '\u{0}' {
      if c == quote {
        quote = '\u{0}'
      } else if c == '\\' {
        i += 1
      }
    } else if c == '\'' || c == '"' {
      quote = c
    } else if c == '[' {
      depth += 1
    } else if c == ']' {
      if depth == 0 {
        return Some(i)
      }
      depth -= 1
    }
    i += 1
  }
  None
}

///|
fn ek_jp_slice_bounds(
  parts : Array[String],
  n : Int32,
) -> (Int32, Int32, Int32) {
  let get = fn(s : String, default : Int32) -> Int32 {
    let t = ek_jp_trim_space(s)
    if t.length() == 0 {
      default
    } else {
      match ek_try_parse_int(t) {
        Some(v) => v
        None => default
      }
    }
  }
  let min = get(parts[0], 0)
  let max = if parts.length() > 1 { get(parts[1], n) } else { n }
  let step = if parts.length() > 2 { get(parts[2], 1) } else { 1 }
  (min, max, step)
}

///|
fn ek_jsonpath_eval(
  data : @ast.Value,
  path : String,
) -> @ast.Value raise @evaluator.EvalError {
  let chars = path.to_array()
  let n = chars.length()
  if n == 0 || (chars[0] != '$' && chars[0] != '@') {
    raise @evaluator.EvalErr("jsonpath: path must start with $")
  }
  let mut i = 1
  let mut cands : Array[@ast.Value] = [data]
  let mut multi = false
  while i < n {
    let c = chars[i]
    if c == ' ' || c == '\t' || c == '\n' || c == '\r' {
      i += 1
      continue
    }
    if c == '.' {
      i += 1
      if i < n && chars[i] == '.' {
        i += 1
        multi = true
        let all : Array[@ast.Value] = []
        for cand in cands {
          ek_jp_collect_desc(cand, 0, all)
        }
        cands = all
        if i < n && chars[i] == '*' {
          i += 1
          cands = ek_jp_wildcard(cands)
        } else if i < n && chars[i] != '[' && chars[i] != '.' {
          let start = i
          while i < n && chars[i] != '.' && chars[i] != '[' {
            i += 1
          }
          let key = String::from_array(chars[start:i].to_array())
          cands = ek_jp_apply_key(cands, key, true)
        }
        continue
      }
      if i < n && chars[i] == '*' {
        i += 1
        multi = true
        cands = ek_jp_wildcard(cands)
        continue
      }
      let start = i
      while i < n &&
            chars[i] != '.' &&
            chars[i] != '[' &&
            chars[i] != ']' &&
            chars[i] != ' ' {
        i += 1
      }
      if start == i {
        raise @evaluator.EvalErr("jsonpath: expected a key after .")
      }
      let key = String::from_array(chars[start:i].to_array())
      cands = ek_jp_apply_key(cands, key, multi)
    } else if c == '[' {
      let close = match ek_jp_find_bracket(chars, i + 1) {
        Some(v) => v
        None => raise @evaluator.EvalErr("jsonpath: missing ]")
      }
      let inner = String::from_array(chars[i + 1:close].to_array())
      let t = ek_jp_trim_space(inner)
      i = close + 1
      if t == "*" {
        multi = true
        cands = ek_jp_wildcard(cands)
      } else if t.length() > 0 && t[0].to_int().unsafe_to_char() == '?' {
        multi = true
        let expr = t[1:].to_string()
        cands = ek_jp_apply_filter(cands, expr, data)
      } else {
        let colon = ek_jp_split_top(t, ':')
        if colon.length() > 1 {
          multi = true
          let (min, max, step) = ek_jp_slice_bounds(colon, 2147483647)
          cands = ek_jp_apply_slice(cands, min, max, step)
        } else {
          let comma = ek_jp_split_top(t, ',')
          if comma.length() > 1 {
            multi = true
            let next : Array[@ast.Value] = []
            for piece in comma {
              match ek_jp_parse_token(piece) {
                Some(tok) =>
                  for x in ek_jp_apply_token(cands, tok, true) {
                    next.push(x)
                  }
                None => ()
              }
            }
            cands = next
          } else {
            match ek_jp_parse_token(t) {
              Some(tok) => cands = ek_jp_apply_token(cands, tok, multi)
              None =>
                raise @evaluator.EvalErr(
                  "jsonpath: invalid bracket selector " + t,
                )
            }
          }
        }
      }
    } else if c == '(' {
      raise @evaluator.EvalErr("jsonpath: script expressions are not supported")
    } else {
      raise @evaluator.EvalErr("jsonpath: unexpected character in path")
    }
  }
  if multi {
    @ast.ArrayVal(cands)
  } else if cands.length() > 0 && !ek_is_null(cands[0]) {
    cands[0]
  } else {
    @ast.NullVal
  }
}

///|
fn ekuiper_json_functions() -> Array[(String, @evaluator.FnA)] {
  [
    (
      "to_json",
      fn(args) {
        if ek_any_null(args) {
          return @ast.NullVal
        }
        @ast.StrVal(to_json_string(ek_arg(args, 0, "to_json")))
      },
    ),
    (
      "parse_json",
      fn(args) {
        let v = ek_arg(args, 0, "parse_json")
        if ek_is_null(v) || v is @ast.StrVal("null") {
          return @ast.NullVal
        }
        match v {
          @ast.StrVal(s) => {
            let j = @json.parse(s) catch {
              _ => raise @evaluator.EvalErr("parse_json: fail to parse json")
            }
            json_to_value(j)
          }
          _ =>
            raise @evaluator.EvalErr(
              "parse_json: fail to convert " + ek_display(v) + " to string",
            )
        }
      },
    ),
    (
      "json_path_query",
      fn(args) {
        let data = ek_json_value(
          ek_arg(args, 0, "json_path_query"),
          "json_path_query",
        )
        let path = match ek_arg(args, 1, "json_path_query") {
          @ast.StrVal(s) => s
          other =>
            raise @evaluator.EvalErr(
              "json_path_query: invalid jsonPath, must be a string",
            )
        }
        ek_jsonpath_eval(data, path)
      },
    ),
    (
      "json_path_query_first",
      fn(args) {
        let data = ek_json_value(
          ek_arg(args, 0, "json_path_query_first"),
          "json_path_query_first",
        )
        let path = match ek_arg(args, 1, "json_path_query_first") {
          @ast.StrVal(s) => s
          other =>
            raise @evaluator.EvalErr(
              "json_path_query_first: invalid jsonPath, must be a string",
            )
        }
        match ek_jsonpath_eval(data, path) {
          @ast.ArrayVal(xs) =>
            if xs.length() > 0 {
              xs[0]
            } else {
              @ast.NullVal
            }
          other =>
            raise @evaluator.EvalErr(
              "json_path_query_first: query result is not an array",
            )
        }
      },
    ),
    (
      "json_path_exists",
      fn(args) {
        let v = ek_json_value(
          ek_arg(args, 0, "json_path_exists"),
          "json_path_exists",
        ) catch {
          _ => return @ast.BoolVal(false)
        }
        let path = match ek_arg(args, 1, "json_path_exists") {
          @ast.StrVal(s) => s
          _ => return @ast.BoolVal(false)
        }
        let result = ek_jsonpath_eval(v, path) catch { _ => @ast.NullVal }
        match result {
          @ast.NullVal => @ast.BoolVal(false)
          @ast.ArrayVal(xs) => @ast.BoolVal(xs.length() > 0)
          _ => @ast.BoolVal(true)
        }
      },
    ),
  ]
}
