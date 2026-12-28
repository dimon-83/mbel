// SPDX-License-Identifier: Apache-2.0
// eKuiper-compatible builtins: standard-dialect behavior on both engines.

///|
fn expect_expr_err_both(src : String, frag : String, label : String) -> Unit {
  for mode in [@engine.Walk, @engine.Vm] {
    let inst = @engine.new()
    @engine.Engine::set_engine(inst, mode)
    let which = match mode {
      @engine.Walk => "walk"
      @engine.Vm => "vm"
    }
    try {
      ignore(@engine.Engine::eval_expr(inst, src, @ast.ObjectVal([])))
      abort(label + ": expected error on " + which)
    } catch {
      @engine.EngineErr(msg) =>
        if !msg.contains(frag) {
          abort(
            label + ": error '" + msg + "' lacks '" + frag + "' on " + which,
          )
        }
    }
  }
}

///|
fn expect_expr_near(src : String, expected : Double, label : String) -> Unit {
  for mode in [@engine.Walk, @engine.Vm] {
    let inst = @engine.new()
    @engine.Engine::set_engine(inst, mode)
    let got = @engine.Engine::eval_expr(inst, src, @ast.ObjectVal([])) catch {
      @engine.EngineErr(msg) => abort(label + ": " + msg)
    }
    match got {
      @ast.NumVal(d) =>
        if d < expected - 1.0e-12 || d > expected + 1.0e-12 {
          abort(label + ": value mismatch")
        }
      _ => abort(label + ": expected a float")
    }
  }
}

///|
test "eKuiper math builtins" {
  expect_expr_both("acos(1)", @ast.NumVal(0.0), "acos")
  expect_expr_both("asin(0)", @ast.NumVal(0.0), "asin")
  expect_expr_both("atan(0)", @ast.NumVal(0.0), "atan")
  expect_expr_both("atan2(0,1)", @ast.NumVal(0.0), "atan2")
  expect_expr_both("cos(0)", @ast.NumVal(1.0), "cos")
  expect_expr_both("sin(0)", @ast.NumVal(0.0), "sin")
  expect_expr_both("tan(0)", @ast.NumVal(0.0), "tan")
  expect_expr_both("cosh(0)", @ast.NumVal(1.0), "cosh")
  expect_expr_both("sinh(0)", @ast.NumVal(0.0), "sinh")
  expect_expr_both("tanh(0)", @ast.NumVal(0.0), "tanh")
  expect_expr_both("exp(0)", @ast.NumVal(1.0), "exp")
  expect_expr_both("ln(1)", @ast.NumVal(0.0), "ln")
  expect_expr_both("log(100)", @ast.NumVal(2.0), "log10")
  expect_expr_both("log(2,8)", @ast.NumVal(3.0), "log base")
  expect_expr_both("sqrt(9)", @ast.NumVal(3.0), "sqrt")
  expect_expr_both("mod(10,3)", @ast.NumVal(1.0), "mod")
  expect_expr_both("sign(-3)", @ast.IntVal(-1L), "sign")
  expect_expr_both("sign(0)", @ast.IntVal(0L), "sign zero")
  expect_expr_both("ceiling(1.2)", @ast.NumVal(2.0), "ceiling")
  expect_expr_both("power(2,3)", @ast.NumVal(8.0), "power")
  expect_expr_both("pow(2,4)", @ast.NumVal(16.0), "pow")
  expect_expr_near("pi()", 3.141592653589793, "pi")
  expect_expr_near("cot(1)", 0.6420926159343306, "cot")
  expect_expr_both("radians(0)", @ast.NumVal(0.0), "radians")
  expect_expr_both("degrees(0)", @ast.NumVal(0.0), "degrees")
  expect_expr_both("round(42.4382,2)", @ast.NumVal(42.44), "round digits")
  expect_expr_both("trunc(25.987,2)", @ast.NumVal(25.99), "trunc")
  // eKuiper's NaN -> nil rules and domain errors.
  expect_expr_both("acos(2)", @ast.NullVal, "acos domain")
  expect_expr_both("sqrt(4)", @ast.NumVal(2.0), "sqrt ok")
  expect_expr_err_both("sqrt(-1)", "sqrt", "sqrt domain")
  expect_expr_err_both("ln(-1)", "ln", "ln domain")
}

///|
test "eKuiper conv base conversion" {
  expect_expr_both("conv(\"a\",16,2)", @ast.StrVal("1010"), "conv a")
  expect_expr_both("conv(\"6E\",18,8)", @ast.StrVal("172"), "conv 6E")
  expect_expr_both("conv(-17,10,-18)", @ast.StrVal("-H"), "conv signed")
  expect_expr_both("conv(255,10,-16)", @ast.StrVal("FF"), "conv ignore sign")
  // eKuiper's getValidPrefix stops at 'x' for base 16, so "0x10" -> "0".
  expect_expr_both("conv(\"0x10\",16,10)", @ast.StrVal("0"), "conv prefix")
  expect_expr_both("conv(1,1,10)", @ast.NullVal, "conv bad base")
}

///|
test "eKuiper string builtins" {
  expect_expr_both("endswith(\"hello\",\"lo\")", @ast.BoolVal(true), "endswith")
  expect_expr_both(
    "startswith(\"hello\",\"he\")",
    @ast.BoolVal(true),
    "startswith",
  )
  expect_expr_both("indexof(\"hello\",\"ll\")", @ast.IntVal(2L), "indexof")
  expect_expr_both("indexof(\"👍a\",\"a\")", @ast.IntVal(4L), "indexof bytes")
  expect_expr_both("length(\"👍\")", @ast.IntVal(1L), "length runes")
  expect_expr_both("length([1,2,3])", @ast.IntVal(3L), "length array")
  expect_expr_both("length(nil)", @ast.IntVal(0L), "length null")
  expect_expr_both("numbytes(\"👍\")", @ast.IntVal(4L), "numbytes")
  expect_expr_both("lpad(\"a\",2)", @ast.StrVal("  a"), "lpad")
  expect_expr_both("rpad(\"a\",2)", @ast.StrVal("a  "), "rpad")
  expect_expr_both("ltrim(\"  a \")", @ast.StrVal("a "), "ltrim")
  expect_expr_both("rtrim(\" a  \")", @ast.StrVal(" a"), "rtrim")
  expect_expr_both("substring(\"hello\",1,3)", @ast.StrVal("el"), "substring")
  expect_expr_both(
    "substring(\"hello\",2)",
    @ast.StrVal("llo"),
    "substring tail",
  )
  expect_expr_both(
    "substring(\"👍a\",0,4)",
    @ast.StrVal("👍"),
    "substring bytes",
  )
  expect_expr_both(
    "split_value(\"/a/b/c\",\"/\",-1)",
    @ast.StrVal("c"),
    "split_value negative",
  )
  expect_expr_both(
    "split_value(\"/a/b/c\",\"/\",3)",
    @ast.StrVal("c"),
    "split_value",
  )
  expect_expr_err_both(
    "split_value(\"/a/b\",\"/\",5)", "out of index", "split_value range",
  )
  // concat keeps expr's array form and adds eKuiper's string form.
  expect_expr_both(
    "concat(\"a\",1,\"b\")",
    @ast.StrVal("a1b"),
    "concat strings",
  )
  expect_expr_both(
    "concat([1],[2])",
    @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L)]),
    "concat arrays",
  )
  // eKuiper's repeat returns an array; expr's repeat stays string repeat.
  expect_expr_both("repeat(\"ab\",2)", @ast.StrVal("abab"), "expr repeat")
  expect_expr_both(
    "array_repeat(\"a\",2)",
    @ast.ArrayVal([@ast.StrVal("a"), @ast.StrVal("a")]),
    "array_repeat",
  )
  expect_expr_both(
    "format(12332.1234567,4)",
    @ast.StrVal("12332.1235"),
    "format default",
  )
  expect_expr_both(
    "format(12332.1234567,4,\"en_US\")",
    @ast.StrVal("12,332.1235"),
    "format en_US",
  )
  expect_expr_both(
    "format(123456.78,2,\"de_DE\")",
    @ast.StrVal("123.456,78"),
    "format de_DE",
  )
  expect_expr_both(
    "format(123456.78,2,\"de_CH\")",
    @ast.StrVal("123'456.78"),
    "format de_CH",
  )
}

///|
test "eKuiper regexp builtins" {
  expect_expr_both(
    "regexp_matches(\"abc123\",\"\\\\d+\")",
    @ast.BoolVal(true),
    "regexp_matches",
  )
  expect_expr_both(
    "regexp_replace(\"a1b22\",\"(\\\\d+)\",\"[$1]\")",
    @ast.StrVal("a[1]b[22]"),
    "regexp_replace capture",
  )
  expect_expr_both(
    "regexp_replace(\"ab\", \"(?<x>a)\", \"${x}${x}\")",
    @ast.StrVal("aab"),
    "regexp_replace named",
  )
  expect_expr_both(
    "regexp_replace(\"ab\", \"a\", \"$$\")",
    @ast.StrVal("$b"),
    "regexp_replace dollar",
  )
  expect_expr_both(
    "regexp_substr(\"abc123\",\"\\\\d+\")",
    @ast.StrVal("123"),
    "regexp_substr",
  )
  expect_expr_both(
    "regexp_substr(\"abc\",\"z\")",
    @ast.StrVal(""),
    "regexp_substr miss",
  )
}

///|
test "eKuiper array builtins" {
  expect_expr_both(
    "array_create(1,nil,2)",
    @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L)]),
    "array_create",
  )
  expect_expr_both("array_create(nil)", @ast.NullVal, "array_create empty")
  expect_expr_both("cardinality(nil)", @ast.IntVal(0L), "cardinality null")
  expect_expr_both("cardinality([1,2])", @ast.IntVal(2L), "cardinality")
  expect_expr_both(
    "array_cardinality([1,nil,2])",
    @ast.IntVal(2L),
    "array_cardinality",
  )
  expect_expr_both(
    "array_position([1,2,1],1)",
    @ast.IntVal(0L),
    "array_position",
  )
  expect_expr_both(
    "array_positions([1,2,1],1)",
    @ast.ArrayVal([@ast.IntVal(0L), @ast.IntVal(2L)]),
    "array_positions",
  )
  expect_expr_both(
    "array_last_position([1,2,1],1)",
    @ast.IntVal(2L),
    "array_last_position",
  )
  expect_expr_both("array_position(nil,1)", @ast.IntVal(-1L), "position null")
  expect_expr_both("element_at([1,2,3],-1)", @ast.IntVal(3L), "element_at neg")
  expect_expr_both(
    "element_at({a:1},\"a\")",
    @ast.IntVal(1L),
    "element_at object",
  )
  expect_expr_both(
    "array_contains([1,2],2)",
    @ast.BoolVal(true),
    "array_contains",
  )
  expect_expr_both(
    "array_contains(nil,1)",
    @ast.BoolVal(false),
    "array_contains null",
  )
  expect_expr_both(
    "array_contains_any([1,2],[3,2])",
    @ast.BoolVal(true),
    "contains_any",
  )
  expect_expr_both(
    "array_remove([1,2,1],1)",
    @ast.ArrayVal([@ast.IntVal(2L)]),
    "array_remove",
  )
  expect_expr_both(
    "array_union([1,2],[2,3])",
    @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L), @ast.IntVal(3L)]),
    "array_union",
  )
  expect_expr_both(
    "array_intersect([1,2,2,3],[2,2,4])",
    @ast.ArrayVal([@ast.IntVal(2L)]),
    "array_intersect",
  )
  expect_expr_both(
    "array_except([1,2,2,3],[2])",
    @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(3L)]),
    "array_except",
  )
  expect_expr_both(
    "array_flatten([[1,2],[3]])",
    @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L), @ast.IntVal(3L)]),
    "array_flatten",
  )
  expect_expr_both(
    "array_distinct([1,1,{a:1},{a:1}])",
    @ast.ArrayVal([
      @ast.IntVal(1L),
      @ast.ObjectVal([("a", @ast.IntVal(1L))]),
      @ast.ObjectVal([("a", @ast.IntVal(1L))]),
    ]),
    "array_distinct",
  )
  expect_expr_both("array_max([1,2,3])", @ast.IntVal(3L), "array_max int")
  expect_expr_both("array_min([1,2,3])", @ast.IntVal(1L), "array_min")
  expect_expr_both("array_max([1.5,2.5])", @ast.NumVal(2.5), "array_max float")
  expect_expr_both(
    "array_max([\"a\",\"b\"])",
    @ast.StrVal("b"),
    "array_max string",
  )
  expect_expr_both("array_avg([1,2,3])", @ast.NumVal(2.0), "array_avg")
  expect_expr_both(
    "array_join([1,nil,3],\",\",\"x\")",
    @ast.StrVal("1,x,3"),
    "array_join",
  )
  expect_expr_both(
    "array_sort([3,2,\"b\",\"a\"])",
    @ast.ArrayVal([
      @ast.IntVal(2L),
      @ast.IntVal(3L),
      @ast.StrVal("a"),
      @ast.StrVal("b"),
    ]),
    "array_sort",
  )
  expect_expr_both(
    "array_concat([1],[2,3])",
    @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(2L), @ast.IntVal(3L)]),
    "array_concat",
  )
  expect_expr_both(
    "sequence(1,5,2)",
    @ast.ArrayVal([@ast.IntVal(1L), @ast.IntVal(3L), @ast.IntVal(5L)]),
    "sequence",
  )
  expect_expr_both(
    "sequence(3,1)",
    @ast.ArrayVal([@ast.IntVal(3L), @ast.IntVal(2L), @ast.IntVal(1L)]),
    "sequence default step",
  )
  expect_expr_both(
    "array_map(\"upper\",[\"a\",\"b\"])",
    @ast.ArrayVal([@ast.StrVal("A"), @ast.StrVal("B")]),
    "array_map",
  )
  expect_expr_err_both(
    "array_map(\"nosuch\",[1])", "unknown built-in function", "array_map unknown",
  )
  expect_expr_both(
    "kvpair_array_to_obj([{key:\"k\",value:1}])",
    @ast.ObjectVal([("k", @ast.IntVal(1L))]),
    "kvpair_array_to_obj",
  )
  expect_expr_err_both(
    "sequence(1,2,0)", "should not be zero", "sequence zero step",
  )
}

///|
test "eKuiper object builtins" {
  expect_expr_both(
    "object([\"a\",\"b\"],[1,2])",
    @ast.ObjectVal([("a", @ast.IntVal(1L)), ("b", @ast.IntVal(2L))]),
    "object",
  )
  expect_expr_both("object([],[])", @ast.NullVal, "object empty")
  expect_expr_err_both("object([],[1])", "lengths differ", "object mismatch")
  expect_expr_both(
    "zip([[\"a\",1],[\"b\",2]])",
    @ast.ObjectVal([("a", @ast.IntVal(1L)), ("b", @ast.IntVal(2L))]),
    "zip",
  )
  expect_expr_both(
    "items({a:1})",
    @ast.ArrayVal([@ast.ArrayVal([@ast.StrVal("a"), @ast.IntVal(1L)])]),
    "items",
  )
  expect_expr_both(
    "object_construct(\"a\",1,\"b\",2)",
    @ast.ObjectVal([("a", @ast.IntVal(1L)), ("b", @ast.IntVal(2L))]),
    "object_construct",
  )
  expect_expr_both(
    "object_concat({a:1,b:2},{b:3})",
    @ast.ObjectVal([("a", @ast.IntVal(1L)), ("b", @ast.IntVal(3L))]),
    "object_concat",
  )
  expect_expr_both(
    "erase({a:1,b:2},\"a\")",
    @ast.ObjectVal([("b", @ast.IntVal(2L))]),
    "erase string",
  )
  expect_expr_both(
    "erase({a:1,b:2},[\"a\",\"b\"])",
    @ast.ObjectVal([]),
    "erase array",
  )
  expect_expr_both(
    "object_pick({a:1,b:2},\"a\")",
    @ast.ObjectVal([("a", @ast.IntVal(1L))]),
    "object_pick",
  )
  expect_expr_both(
    "object_pick({a:{b:1,c:2},d:3},\"a.b\")",
    @ast.ObjectVal([("a", @ast.ObjectVal([("b", @ast.IntVal(1L))]))]),
    "object_pick dotted",
  )
  expect_expr_both(
    "obj_to_kvpair_array({a:1})",
    @ast.ArrayVal([
      @ast.ObjectVal([("key", @ast.StrVal("a")), ("value", @ast.IntVal(1L))]),
    ]),
    "obj_to_kvpair_array",
  )
  expect_expr_both("object_size({a:1,b:2})", @ast.IntVal(2L), "object_size")
  expect_expr_both("object_size(nil)", @ast.IntVal(0L), "object_size null")
}

///|
test "eKuiper time builtins" {
  expect_expr_both(
    "format_time(date(\"2019-01-01 00:00:00\"),\"yyyy-MM-dd HH:mm:ss\")",
    @ast.StrVal("2019-01-01 00:00:00"),
    "format_time",
  )
  expect_expr_both(
    "format_time(date(\"2019-01-01 00:00:00\"),\"yyyy/MM/dd HH:mm:ssSSS XXX\")",
    @ast.StrVal("2019/01/01 00:00:00.000 +00:00"),
    "format_time fractional/tz",
  )
  expect_expr_both(
    "format_time(date(\"2019-01-01\"),\"yyyy'年'MM'月'dd\")",
    @ast.StrVal("2019年01月01"),
    "format_time quoted",
  )
  expect_expr_both(
    "day_name(date(\"2019-01-01\"))",
    @ast.StrVal("Tuesday"),
    "day_name",
  )
  expect_expr_both(
    "month_name(date(\"2019-01-01\"))",
    @ast.StrVal("January"),
    "month_name",
  )
  expect_expr_both(
    "day_of_month(date(\"2019-01-01\"))",
    @ast.IntVal(1L),
    "day_of_month",
  )
  expect_expr_both("day(date(\"2019-01-01\"))", @ast.IntVal(1L), "day alias")
  // Go's time.Weekday: Sunday is 0 (Tuesday is 2), matching eKuiper's
  // implementation (its docs say Sunday is 1; the source wins).
  expect_expr_both(
    "day_of_week(date(\"2019-01-01\"))",
    @ast.IntVal(2L),
    "day_of_week",
  )
  expect_expr_both(
    "day_of_year(date(\"2019-12-31\"))",
    @ast.IntVal(365L),
    "day_of_year",
  )
  expect_expr_both(
    "last_day(date(\"2019-02-10\"))",
    @ast.StrVal("2019-02-28"),
    "last_day",
  )
  expect_expr_both("from_days(1)", @ast.StrVal("1970-01-01"), "from_days")
  expect_expr_both("from_days(0)", @ast.NullVal, "from_days zero")
  expect_expr_both(
    "from_unix_time(1)",
    @ast.StrVal("1970-01-01 00:00:01"),
    "from_unix_time",
  )
  expect_expr_both(
    "to_seconds(date(\"2019-01-01 00:00:00\"))",
    @ast.IntVal(1546300800L),
    "to_seconds",
  )
  expect_expr_both(
    "date_diff(date(\"2019-01-01 00:00:00\"),date(\"2019-01-02 00:00:00\"))",
    @ast.IntVal(86400000000000L),
    "date_diff",
  )
  expect_expr_both(
    "date_calc(date(\"2019-01-01 00:00:00\"),\"1h30m\")",
    @ast.StrVal("2019-01-01 01:30:00"),
    "date_calc",
  )
  expect_expr_both(
    "date_calc(date(\"2019-01-01 00:00:00\"),\"-1h30m\")",
    @ast.StrVal("2018-12-31 22:30:00"),
    "date_calc negative",
  )
  expect_expr_both(
    "hour(date(\"2019-01-01 13:04:05\"))",
    @ast.IntVal(13L),
    "hour",
  )
  expect_expr_both(
    "minute(date(\"2019-01-01 13:04:05\"))",
    @ast.IntVal(4L),
    "minute",
  )
  expect_expr_both(
    "second(date(\"2019-01-01 13:04:05\"))",
    @ast.IntVal(5L),
    "second",
  )
  expect_expr_both(
    "microsecond(date(\"2019-01-01 13:04:05\"))",
    @ast.IntVal(0L),
    "microsecond",
  )
  expect_expr_both("month(date(\"2019-12-01\"))", @ast.IntVal(12L), "month")
}

///|
test "eKuiper hash builtins" {
  expect_expr_both(
    "md5(\"abc\")",
    @ast.StrVal("900150983cd24fb0d6963f7d28e17f72"),
    "md5",
  )
  expect_expr_both(
    "sha1(\"abc\")",
    @ast.StrVal("a9993e364706816aba3e25717850c26c9cd0d89d"),
    "sha1",
  )
  expect_expr_both(
    "sha256(\"abc\")",
    @ast.StrVal(
      "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
    ),
    "sha256",
  )
  expect_expr_both(
    "sha384(\"abc\")",
    @ast.StrVal(
      "cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed8086072ba1e7cc2358baeca134c825a7",
    ),
    "sha384",
  )
  expect_expr_both(
    "sha512(\"abc\")",
    @ast.StrVal(
      "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f",
    ),
    "sha512",
  )
  // Multi-block padding (> 64 bytes) and CRC32.
  expect_expr_both(
    "md5(repeat(\"a\",100))",
    @ast.StrVal("36a92cc94a9e0fa21f625f8bfb007adf"),
    "md5 long",
  )
  expect_expr_both(
    "sha256(repeat(\"a\",100))",
    @ast.StrVal(
      "2816597888e4a0d3a36b82b83316ab32680eb8f00f8cd3b904d681246d285a0e",
    ),
    "sha256 long",
  )
  expect_expr_both(
    "sha1(repeat(\"a\",200))",
    @ast.StrVal("e61cfffe0d9195a525fc6cf06ca2d77119c24a40"),
    "sha1 long",
  )
  expect_expr_both(
    "sha384(repeat(\"a\",200))",
    @ast.StrVal(
      "0691b6e978614b67d60557b2a2cddd53406508522efa21c624dbbfa8ab6e726d5c586b489c7c09f24109a64c10211d48",
    ),
    "sha384 long",
  )
  expect_expr_both(
    "sha512(repeat(\"a\",200))",
    @ast.StrVal(
      "4b11459c33f52a22ee8236782714c150a3b2c60994e9acee17fe68947a3e6789f31e7668394592da7bef827cddca88c4e6f86e4df7ed1ae6cba71f3e98faee9f",
    ),
    "sha512 long",
  )
  expect_expr_both("crc32(\"123456789\")", @ast.StrVal("cbf43926"), "crc32")
  expect_expr_both("crc32(\"\")", @ast.StrVal("0"), "crc32 empty")
  expect_expr_both("md5(nil)", @ast.NullVal, "md5 null")
}

///|
test "eKuiper JSON builtins and JSONPath subset" {
  expect_expr_both("to_json({a:1})", @ast.StrVal("{\"a\":1}"), "to_json")
  expect_expr_both("to_json(nil)", @ast.NullVal, "to_json null")
  expect_expr_both(
    "parse_json(\"{\\\"a\\\":1}\")",
    @ast.ObjectVal([("a", @ast.IntVal(1L))]),
    "parse_json",
  )
  expect_expr_both("parse_json(nil)", @ast.NullVal, "parse_json null")
  expect_expr_both(
    "parse_json(\"null\")",
    @ast.NullVal,
    "parse_json null literal",
  )
  let data = "{age:37,friends:[{first:\"Dale\",age:44},{first:\"Roger\",age:68}],\"my.follower\":\"Miller\",children:[1,2,3]}"
  expect_expr_both(
    "json_path_query(" + data + ",\"$.age\")",
    @ast.IntVal(37L),
    "json_path scalar",
  )
  expect_expr_both(
    "json_path_query(" + data + ",\"$.friends[*].first\")",
    @ast.ArrayVal([@ast.StrVal("Dale"), @ast.StrVal("Roger")]),
    "json_path wildcard",
  )
  expect_expr_both(
    "json_path_query(" + data + ",\"$.friends[? @.age>60].first\")",
    @ast.ArrayVal([@ast.StrVal("Roger")]),
    "json_path filter",
  )
  expect_expr_both(
    "json_path_query(" + data + ",\"$[\\\"my.follower\\\"]\")",
    @ast.StrVal("Miller"),
    "json_path quoted key",
  )
  expect_expr_both(
    "json_path_query(" + data + ",\"$.children[1:3]\")",
    @ast.ArrayVal([@ast.IntVal(2L), @ast.IntVal(3L)]),
    "json_path slice",
  )
  expect_expr_both(
    "json_path_query(" + data + ",\"$.children[-1]\")",
    @ast.IntVal(3L),
    "json_path negative index",
  )
  expect_expr_both(
    "json_path_query(" + data + ",\"$..first\")",
    @ast.ArrayVal([@ast.StrVal("Dale"), @ast.StrVal("Roger")]),
    "json_path recursive",
  )
  expect_expr_both(
    "json_path_query_first({a:[1,2]},\"$.a[*]\")",
    @ast.IntVal(1L),
    "json_path_query_first",
  )
  expect_expr_both(
    "json_path_exists(" + data + ",\"$.friends[? @.age>60]\")",
    @ast.BoolVal(true),
    "json_path_exists",
  )
  expect_expr_both(
    "json_path_exists(" + data + ",\"$.missing\")",
    @ast.BoolVal(false),
    "json_path_exists miss",
  )
  expect_expr_err_both(
    "json_path_query({a:1},\"$.missing\")", "unknown key", "json_path missing",
  )
}

///|
test "eKuiper conversion, encoding and misc builtins" {
  expect_expr_both(
    "cast(101.5,\"bigint\")",
    @ast.IntVal(101L),
    "cast bigint float",
  )
  expect_expr_both(
    "cast(\"12\",\"bigint\")",
    @ast.IntVal(12L),
    "cast bigint string",
  )
  // eKuiper's ToType(bigint) -> ToInt(CONVERT_ALL): strings go through
  // Go strconv.ParseInt (no fractional literals); numeric floats truncate.
  expect_expr_err_both(
    "cast(\"1.9\",\"bigint\")", "invalid integer", "cast bigint fractional string",
  )
  expect_expr_both(
    "cast(1.9,\"bigint\")",
    @ast.IntVal(1L),
    "cast bigint fractional number",
  )
  expect_expr_both("cast(1,\"float\")", @ast.NumVal(1.0), "cast float")
  expect_expr_both("cast(1,\"string\")", @ast.StrVal("1"), "cast string")
  expect_expr_both("cast(1,\"boolean\")", @ast.BoolVal(true), "cast boolean")
  expect_expr_both(
    "cast(\"false\",\"boolean\")",
    @ast.BoolVal(false),
    "cast boolean string",
  )
  expect_expr_both(
    "cast(\"Ynl0ZWE=\",\"bytea\")",
    @ast.BytesVal(@builtin.utf8_encode("bytea")),
    "cast bytea",
  )
  expect_expr_both(
    "encode(\"hello\",\"base64\")",
    @ast.StrVal("aGVsbG8="),
    "encode",
  )
  expect_expr_both(
    "decode(\"aGVsbG8=\",\"base64\")",
    @ast.BytesVal(@builtin.utf8_encode("hello")),
    "decode",
  )
  expect_expr_both(
    "decompress(compress(\"hello world\",\"zlib\"),\"zlib\")",
    @ast.BytesVal(@builtin.utf8_encode("hello world")),
    "zlib roundtrip",
  )
  expect_expr_both(
    "decompress(compress(\"hello world\",\"gzip\"),\"gzip\")",
    @ast.BytesVal(@builtin.utf8_encode("hello world")),
    "gzip roundtrip",
  )
  expect_expr_both(
    "decompress(compress(\"hello world\",\"flate\"),\"flate\")",
    @ast.BytesVal(@builtin.utf8_encode("hello world")),
    "flate roundtrip",
  )
  expect_expr_err_both(
    "compress(\"x\",\"zstd\")", "not supported", "zstd unsupported",
  )
  expect_expr_both("chr(65)", @ast.IntVal(65L), "chr int")
  expect_expr_both("chr(\"A\")", @ast.IntVal(65L), "chr string")
  expect_expr_both("hex2dec(\"0x10\")", @ast.IntVal(16L), "hex2dec")
  expect_expr_both("hex2dec(\"ff\")", @ast.IntVal(255L), "hex2dec bare")
  expect_expr_both("dec2hex(16)", @ast.StrVal("0x10"), "dec2hex")
  expect_expr_both("dec2hex(-16)", @ast.StrVal("0x-10"), "dec2hex negative")
  expect_expr_both("isnull(nil)", @ast.BoolVal(true), "isnull")
  expect_expr_both("isnull(0)", @ast.BoolVal(false), "isnull value")
  expect_expr_both("coalesce(nil,nil,5)", @ast.IntVal(5L), "coalesce")
  expect_expr_both("coalesce(nil,nil)", @ast.NullVal, "coalesce all null")
  expect_expr_both("coalesce(1,nil)", @ast.IntVal(1L), "coalesce first")
}
