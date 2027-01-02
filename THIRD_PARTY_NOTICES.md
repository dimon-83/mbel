# Third-party notices

mbel's own work is distributed under the Apache License 2.0 (see
[LICENSE](LICENSE)). This file records the third-party material the
module redistributes, together with the terms that apply to it.

## expr-lang/expr

- Project: expr-lang/expr — <https://github.com/expr-lang/expr>
- Transcribed revision: `4b31df3a2e0eefec04c017a82a00e0f08541d3e4`
  (eight commits after tag `v1.17.8`; this is the revision recorded as
  the alignment baseline in `docs/expr-gap-analysis.md`)
- License: MIT
- Copyright: Copyright (c) 2018 Anton Medvedev

### Covered material

| mbel file | Upstream source | Transcribed content |
| --- | --- | --- |
| [`expr_test/want_table_test.mbt`](expr_test/want_table_test.mbt) | `expr_test.go`, `TestExpr` want table | 167-row expression/expected-value table; 148 rows are transcribed and exercised, 19 are documented skips (see the file header) |
| [`expr_test/checker_ok_test.mbt`](expr_test/checker_ok_test.mbt) | `checker/checker_test.go`, `TestCheck` | 112-row "must compile cleanly" table; 107 rows are transcribed and exercised, 5 are documented skips |
| [`expr_test/parse_want_data_test.mbt`](expr_test/parse_want_data_test.mbt) | `parser/parser_test.go`, `TestParse` | 105-row input table; the expected column is the reference expr parser's AST rendered in mbel's `dump()` convention |
| [`expr_test/parse_want_test.mbt`](expr_test/parse_want_test.mbt) | `parser/parser_test.go`, `TestParse` | the 9 documented-skip rows reproduce upstream inputs; the test harness around them is original |
| [`tools/parse_corpus.txt`](tools/parse_corpus.txt) | `parser/parser_test.go`, `TestParse` | the 105 upstream inputs, one per line, as the parser oracle's corpus |
| [`expr_test/optimizer_sample_data_test.mbt`](expr_test/optimizer_sample_data_test.mbt) | `optimizer/optimizer_test.go`, `TestOptimize` | 43-row input/expected-value table |
| [`tools/time_oracle/main.go`](tools/time_oracle/main.go) | `builtin/builtin.go`, `date` | the seven-layout fallback scan used to freeze expr's `date()` results |

What is transcribed is upstream test fixtures and one small piece of
upstream parsing logic: the expression source strings and their expected
values in the tables above, the 105-row `TestParse` corpus, the 43-row
`TestOptimize` sample, and the seven-layout `date()` scan. The material
around them — the environment mirror of `mock.Env`, the canonical JSON
serializer, the dual-engine harness, the `r###` row labels, the skip
documentation and the oracle drivers — is original mbel work and remains
under Apache-2.0.

Because those files combine Apache-2.0 material with MIT material, each
carries `SPDX-License-Identifier: Apache-2.0 AND MIT` and points here.
The generated fixtures get that header from their generators
(`tools/gen_parse_mbt.py`, `tools/gen_optimizer_sample.py`), so
regeneration cannot drop it. Redistributing the files, or a source
package that contains them, requires retaining the MIT notice below.

### MIT license text

MIT License

Copyright (c) 2018 Anton Medvedev

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

Beyond the Jexl material, the expr transcriptions listed above and the
Unicode Character Database ranges in `evaluator/unicode_classes.mbt`
(see the UCD section below), no other file transcribes third-party
source or test data. Build-time dependencies such as `moonbitlang/core`
come from the MoonBit registry and are not redistributed in this
module's source package.

## TomFrost/Jexl

- Project: TomFrost/Jexl — <https://github.com/TomFrost/Jexl>
- Transcribed revision: tag `v2.3.0` (the version the stage-3
  differential harness in `tools/` runs against; see `tools/README.md`)
- License: MIT
- Copyright: Copyright (c) 2020 Tom Shawver

### Covered material

| mbel file | Upstream source | Ported content |
| --- | --- | --- |
| [`ast/ast.mbt`](ast/ast.mbt) | `lib/parser/handlers.js` | the AST node taxonomy the ported parser builds — `Literal`, `Identifier`, `BinaryExpression`, `UnaryExpression`, `ConditionalExpression`, `ArrayLiteral`, `ObjectLiteral`, `FilterExpression`, `FunctionCall` — and its operand layout |
| [`engine/engine.mbt`](engine/engine.mbt) | `lib/Jexl.js` | the Jexl instance: element registry, transform/function pools, per-instance operator add/remove, compile/eval entry points |
| [`engine/expression.mbt`](engine/expression.mbt) | `lib/Expression.js` | lazy compile with AST caching bound to an instance's element registry |
| [`lexer/lexer.mbt`](lexer/lexer.mbt) | `lib/Lexer.js` | tokenization behavior: longest-first element matching, word-boundary rules for identifier-like symbols, numeric/identifier recognition, quote unescaping |
| [`grammar/grammar.mbt`](grammar/grammar.mbt) | `lib/grammar.js` | token-type classification and the element definitions (symbols, precedence, associativity) visible to the lexer and parser |
| [`parser/parser.mbt`](parser/parser.mbt) | `lib/parser/Parser.js`, `lib/parser/handlers.js`, `lib/parser/states.js` | the finite-state-machine parser and its cursor-based AST construction |
| [`evaluator/evaluator.mbt`](evaluator/evaluator.mbt) | `lib/evaluator/Evaluator.js`, `lib/evaluator/handlers.js` | tree-walking evaluation, operator/transform dispatch, eval-on-demand operators |
| [`evaluator/semantics.mbt`](evaluator/semantics.mbt) | `lib/grammar.js` eval functions | JavaScript value semantics: loose equality, truthiness, ToNumber/ToString coercions |
| [`engine_test/engine_test.mbt`](engine_test/engine_test.mbt) | `__tests__/lib/Jexl.test.js`, `__tests__/lib/Expression.test.js` | the Jest test cases, transcribed as blackbox tests |
| [`lexer_test/lexer_test.mbt`](lexer_test/lexer_test.mbt) | `__tests__/lib/Lexer.test.js` | the Jest lexer suite, transcribed verbatim as parity oracle |
| [`parser_test/parser_test.mbt`](parser_test/parser_test.mbt) | `__tests__/lib/parser/Parser.test.js` | the Jest parser suite; expected AST shapes mirror the JS `toEqual` expectations verbatim |
| [`evaluator_test/evaluator_test.mbt`](evaluator_test/evaluator_test.mbt) | `__tests__/lib/evaluator/Evaluator.test.js` | the Jest evaluator suite, transcribed as blackbox tests |

What is ported is the upstream behavior and the upstream test suites.
The MoonBit material around them — the hand-written scanner replacing
Jexl's regex split, the synchronous collapse of the Promise machinery,
the dual-engine harness — is original mbel work and remains under
Apache-2.0.

Because those files combine Apache-2.0 material with MIT material, each
carries `SPDX-License-Identifier: Apache-2.0 AND MIT` and
`SPDX-FileCopyrightText: 2020 Tom Shawver`, and points here.
Redistributing the files, or a source package that contains them,
requires retaining the MIT notice below.

The generated differential corpus (`tools/corpus.txt` and the test data
derived from it) is produced by running expressions through both
engines; it contains no transcribed Jexl source.

### MIT license text

MIT License

Copyright (c) 2020 Tom Shawver

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

## Unicode Character Database (UCD)

- Project: Unicode Character Database — <https://www.unicode.org/ucd/>
- Data used: general categories (`Categories.txt`) and scripts
  (`Scripts.txt`), as embedded in Go's `unicode` package tables
  (Go 1.27, Unicode 17.0.0)
- Redistributed in: [`evaluator/unicode_classes.mbt`](evaluator/unicode_classes.mbt)
  (code-point ranges for `\p{…}` / `\P{…}`)
- License: Unicode License V3 (SPDX: `Unicode-3.0`) —
  <https://www.unicode.org/license.txt>
- Copyright: Copyright © 1991-2026 Unicode, Inc.

### Covered material

| mbel file | Upstream data | Redistributed content |
| --- | --- | --- |
| [`evaluator/unicode_classes.mbt`](evaluator/unicode_classes.mbt) | `Categories.txt`, `Scripts.txt` via Go `unicode` | the code-point range tables for each general category and script (e.g. `Beria_Erfe` = `16EA0..16EB8`, `16EBB..16ED3`, matching `Scripts.txt`) |

The tables are generated by [`tools/unicode_oracle`](tools/unicode_oracle/main.go)
from Go's `unicode` package, so the ranges agree with the reference
`\p{…}` implementation by construction. Because this is a transcription
of Unicode data — not merely a behavioral reimplementation — the file is
licensed `Apache-2.0 AND Unicode-3.0` and the Unicode notice below must
be retained in source and binary distributions (Unicode License V3
condition (a)/(b): the notice appears with all copies, or in associated
documentation).

### Unicode License V3

UNICODE LICENSE V3

COPYRIGHT AND PERMISSION NOTICE

Copyright © 1991-2026 Unicode, Inc.

NOTICE TO USER: Carefully read the following legal agreement. BY
DOWNLOADING, INSTALLING, COPYING OR OTHERWISE USING DATA FILES, AND/OR
SOFTWARE, YOU UNEQUIVOCALLY ACCEPT, AND AGREE TO BE BOUND BY, ALL OF THE
TERMS AND CONDITIONS OF THIS AGREEMENT. IF YOU DO NOT AGREE, DO NOT
DOWNLOAD, INSTALL, COPY, DISTRIBUTE OR USE THE DATA FILES OR SOFTWARE.

Permission is hereby granted, free of charge, to any person obtaining a
copy of data files and any associated documentation (the "Data Files") or
software and any associated documentation (the "Software") to deal in the
Data Files or Software without restriction, including without limitation
the rights to use, copy, modify, merge, publish, distribute, and/or sell
copies of the Data Files or Software, and to permit persons to whom the
Data Files or Software are furnished to do so, provided that either (a)
this copyright and permission notice appear with all copies of the Data
Files or Software, or (b) this copyright and permission notice appear in
associated Documentation.

THE DATA FILES AND SOFTWARE ARE PROVIDED "AS IS", WITHOUT WARRANTY OF ANY
KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT OF
THIRD PARTY RIGHTS.

IN NO EVENT SHALL THE COPYRIGHT HOLDER OR HOLDERS INCLUDED IN THIS NOTICE
BE LIABLE FOR ANY CLAIM, OR ANY SPECIAL INDIRECT OR CONSEQUENTIAL DAMAGES,
OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS,
WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION,
ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THE DATA
FILES OR SOFTWARE.

Except as contained in this notice, the name of a copyright holder shall
not be used in advertising or otherwise to promote the sale, use or other
dealings in these Data Files or Software without prior written
authorization of the copyright holder.
