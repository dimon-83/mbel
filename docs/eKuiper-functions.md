# eKuiper-compatible pure builtins

mbel 0.6.0 ships the expr-lang builtin surface. Alongside it, the
`builtin` package now registers the pure (stateless, deterministic)
subset of eKuiper's SQL built-in functions, so FlowSpec/PipelineSpec
expressions can call them without an SQL front end. Everything below is
available on both execution engines (Walk and Vm).

Conflict policy: expr-lang's existing names keep their expr semantics.
Where eKuiper has a different meaning under the same name, mbel either
overloads unambiguously or provides a documented alias:

| Name | Behavior |
| --- | --- |
| `concat` | array concatenation when every argument is an array (expr); stringifies arguments otherwise (eKuiper) |
| `repeat` | expr string repetition; eKuiper's array repeat is `array_repeat` |
| `round` | expr 1-arg rounding; the eKuiper 2-arg `round(v, precision)` form is added |
| `keys`, `values`, `reverse`, `upper`, `lower`, `trim`, `abs`, `ceil`, `floor`, `bitand/bitor/bitxor/bitnot` | existing expr builtins, compatible for the values eKuiper produces |

## Supported functions

- Math: `acos asin atan atan2 ceiling cos cosh exp ln log mod pi pow power
  sign sin sinh sqrt tan tanh cot radians degrees conv` (plus expr's
  `abs ceil floor round`, with `round(v, precision)`).
- Strings: `endswith startswith indexof length numbytes lpad rpad ltrim
  rtrim substring split_value format format_time regexp_matches
  regexp_replace regexp_substr` (plus expr's `upper lower trim reverse
  concat repeat`).
- Arrays: `array_create array_position array_positions array_last_position
  array_contains array_contains_any array_remove array_intersect
  array_union array_except array_max array_min array_avg array_flatten
  array_distinct array_map array_join array_sort array_concat array_repeat
  sequence array_cardinality cardinality kvpair_array_to_obj`.
- Objects: `object zip items object_construct object_concat erase
  object_pick obj_to_kvpair_array object_size` (plus expr's `keys
  values`).
- Datetime: `format_time date_calc date_diff day_name day_of_month day
  day_of_week day_of_year from_days from_unix_time hour last_day
  microsecond minute month month_name second to_seconds`.
- Hashing: `md5 sha1 sha256 sha384 sha512 crc32` (hex output, lowercase).
- JSON: `to_json parse_json json_path_exists json_path_query
  json_path_query_first` (camel-case expr `toJSON`/`fromJSON` stay
  unchanged).
- Conversion/codec/other: `cast encode decode compress decompress trunc
  chr hex2dec dec2hex isnull coalesce`.

## Semantics notes

- **Datetime values are int64 nanoseconds since the Unix epoch (UTC)** —
  the same unit as mbel's existing `date()`/`now()`/`duration()`. String
  inputs use common ISO/Go layouts; numeric inputs are interpreted as
  nanoseconds, not eKuiper's milliseconds.
- **`date_diff(a, b)` returns `b - a` in int64 nanoseconds**, matching
  eKuiper's `time.Sub` (`time.Duration`) rather than a day count, even
  though eKuiper's documentation prose says "days". **`day_of_week` is
  0-based (Sunday = 0 … Saturday = 6)**, matching Go's `time.Weekday`
  returned by eKuiper's implementation; eKuiper's prose saying Sunday = 1
  is a documentation mismatch.
- **JSON numbers** follow mbel's `fromJSON` mapping: integral values in
  ±(2^53-1) become `IntVal`, other numbers `NumVal`.
- **String indices** (`indexof`, `substring`) are UTF-8 byte offsets, as
  in Go; `length` counts code points for strings.
- **Array/object ordering** follows mbel's insertion order (eKuiper Go
  maps have unspecified order). `array_sort` sorts by the same `%v`
  string rendering eKuiper uses.
- **JSONPath** supports `$`/`@`, dotted keys, bracketed keys, array
  indices (negative from the end), wildcards, recursive descent `..`,
  slices, comma unions, and `[? …]` filters with `== != < <= > >=`,
  `&&`, `||`, `!`, parentheses, literals, and `@`/`$` paths. Arithmetic
  inside filters and `()` script expressions are not supported.
- **Null handling** follows eKuiper's check rules: scalar functions
  return nil where eKuiper returns nil; `endswith/startswith/
  regexp_matches` return false; `indexof` returns -1; `length/
  numbytes/cardinality` return 0.
- **Locale separators** for 3-argument `format` cover a curated CLDR
  subset (the documented `en_US`, `de_DE`, `de_CH` examples and common
  locales); unknown locales raise an error.
- **`cast` follows eKuiper's `ToType`/`ToInt`**: string-to-`bigint` uses
  Go `strconv.ParseInt(..., 0, ...)`, so a fractional string such as
  `"1.9"` is rejected (`invalid integer`); numeric-to-`bigint` is allowed
  and truncates toward zero (`cast(1.9, "bigint")` → `1`). The second
  argument must be one of `bigint`, `float`, `string`, `boolean`,
  `datetime`, `bytea`.

## Documented cuts

Omitted because they are stateful, nondeterministic, clock-reading, or
need host resources — these belong in the operator/FlowSpec layer, not
in the expression function pool:

- Aggregates/analytics/windows/multi-row/multi-column functions
  (`count sum avg min max collect median stddev percentile lag lead
  latest changed_cols unnest row_number …`).
- `rand`, `array_shuffle`, `newuuid`.
- Clock/context functions: `now`/`current_timestamp`/`local_*`/
  `cur_date`/`cur_time`/`tstamp`/`event_time`/`rule_id`/`rule_start`/
  `mqtt`/`meta`/`window_start`/`window_end`/`window_trigger`/
  `last_hit_*`/`get_keyed_state`/`delay`. Existing mbel `now()` keeps
  its expr semantics.
- `convert_tz`: needs timezone-aware datetime values, which mbel's value
  model does not carry (timestamps are UTC instants); formatting is UTC.
- `compress`/`decompress` support `zlib`, `gzip` and `flate`; `zstd` is
  rejected with an error. Decompressed output is capped at 16 MiB.
- `array_map` can call the builtin pool only (eKuiper also restricts it
  to builtin scalar functions); user-defined engine functions are not
  resolved from inside the pool.
- `conv` follows eKuiper's Go implementation (including its prefix
  parsing quirks), `chr` returns the code point as an integer like
  eKuiper's `rune` result, and regexp/RE2 syntax shares the documented
  cuts in [regex.md](en/regex.md).
