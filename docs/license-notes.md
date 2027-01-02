# License notes — what is derived, what is rewritten

This note explains how mbel classifies third-party material, and why
[THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md) lists some files as
"covered" (dual licensed) and not others. It exists so the boundary is
reviewable rather than implicit.

## The two categories

**1. Transcription-level port — MIT applies.**
The upstream source (or its test fixtures) is followed line by line:
same structure, same identifiers, same table rows. This is a
"substantial portion" in the MIT sense, so the file is dual licensed
(`SPDX-License-Identifier: Apache-2.0 AND MIT`), carries the upstream
copyright, and is listed as covered material.

**2. Behavioral reimplementation — Apache-2.0 only.**
The upstream implementation is used as a *specification*: its observable
behavior (semantics, error wording, edge cases) is reproduced in
MoonBit, but the code is written from scratch against that behavior.
No substantial portion of the upstream source is copied, so no MIT
grant is needed for these files. Upstream is still credited as the
semantic reference in each file header and in the notices file.

The distinction is about copied expression, not about equivalence:
a reimplementation can match upstream byte-for-byte on outputs and still
be original code.

## TomFrost/Jexl — a transcription-level port

`ast/`, `lexer/`, `grammar/`, `parser/`, `evaluator/` (evaluator +
semantics), `engine/` (Jexl class + Expression) and the four
corresponding test suites follow Jexl's `lib/*.js` and
`__tests__/lib/*.test.js` closely — the parser state machine, the
element/grammar tables, the evaluator handlers and the JS value
semantics are the upstream structure. All 12 files are therefore
`Apache-2.0 AND MIT` with `SPDX-FileCopyrightText: 2020 Tom Shawver`
and are listed in the Jexl covered-material table.

## expr-lang/expr — reimplementation, plus transcribed fixtures

The following files reproduce upstream content verbatim:

| File | Upstream | Why covered |
| --- | --- | --- |
| `expr_test/want_table_test.mbt` | `expr_test.go` `TestExpr` want table | the expression/expected-value rows are the fixture |
| `expr_test/checker_ok_test.mbt` | `checker/checker_test.go` `TestCheck` | the "must compile cleanly" rows are the fixture |
| `expr_test/parse_want_data_test.mbt` | `parser/parser_test.go` `TestParse` | the 105 inputs and the reference parser's AST shapes |
| `expr_test/parse_want_test.mbt` | `parser/parser_test.go` `TestParse` | the 9 documented-skip rows are upstream inputs |
| `tools/parse_corpus.txt` | `parser/parser_test.go` `TestParse` | the 105 inputs, one per line |
| `expr_test/optimizer_sample_data_test.mbt` | `optimizer/optimizer_test.go` `TestOptimize` | the 43 input/expected-value rows |
| `tools/time_oracle/main.go` | `builtin/builtin.go` `date` | the seven-layout fallback scan |

Everything above carries `SPDX-License-Identifier: Apache-2.0 AND MIT`
and `SPDX-FileCopyrightText: 2018 Anton Medvedev`; the generated fixtures
get that header from their generators, so regeneration cannot drop it.
Everything else on the expr surface is an original MoonBit/Go
reimplementation, written against expr's `builtin.go`, `checker/`,
`compiler/` and parser behavior as the specification. It stays
Apache-2.0:

- `builtin/*.mbt` — math, string, collection, conversion, bitwise, time
  and base64 builtins. expr's Go implementation cannot be copied: mbel
  has no Go runtime, its value model differs (`IntVal`/`NumVal`,
  `ObjectVal`, no reflection), so each function is rewritten around
  mbel's typed dispatch. What is matched is the *result and error
  wording*, verified by probes and the parity suites.
- `expr/{lexer,parser,check,lower,ast,eval}.mbt` — the expr-dialect
  front end: tokenizer, parser, static checker, lowering to the legacy
  AST, and the Eval entry. Written from scratch; the checker reproduces
  expr's `Nature` rules and FileError layout, not its Go source.
- `evaluator/{vm,optimize,aggregates,regex_translate}.mbt` — the
  bytecode VM, constant folder, predicate aggregates and the RE2 →
  core-regex translator. These have no upstream counterpart at all.

The reimplementation boundary is checked behaviorally, not textually:
the Go oracles in `tools/` (`time_oracle`, `parse_oracle`, `regex_oracle`)
freeze upstream results, the Jexl differential harness compares
thousands of expressions byte-for-byte, and the parity suites require
Walk and Vm to agree. Matching behavior is what the port is graded on;
it does not turn rewritten code into copied code.

## Keeping the boundary honest

`tools/check_notices.mjs` (CI job `notices`) enforces the transcription
side: every file listed in the notices must carry the dual SPDX header
and the matching upstream copyright; the required expr and Jexl covered
files must be present; the generators must keep emitting the headers;
every first-party code file must carry an SPDX identifier; and any file
whose header declares itself a Jexl port or an expr transcription must
appear in the covered table. If a file ever moves from category 2 to
category 1 — for example a builtin is replaced by a direct transcription
of `builtin.go` — it must be added to the covered table and the notices
with it.

## 3. Data-level transcription — Unicode License V3

`evaluator/unicode_classes.mbt` is generated from Go's `unicode` package
tables (`tools/unicode_oracle`) so that `\p{…}` agrees with Go's regexp
by construction. The tables originate in the Unicode Character Database
(`Categories.txt`, `Scripts.txt`). This is a third category: not MIT
source, and not a behavioral reimplementation — it is a transcription of
**Unicode data**.

Unicode data is licensed under the **Unicode License V3**
(SPDX `Unicode-3.0`), which requires the copyright + permission notice
to appear with all copies or in associated documentation. Apache-2.0
does not satisfy that on its own, so:

- the file's header carries `SPDX-License-Identifier: Apache-2.0 AND Unicode-3.0`
  and `SPDX-FileCopyrightText: 1991-2026 Unicode, Inc.`;
- the full V3 text ships in [`LICENSE-UNICODE.txt`](../LICENSE-UNICODE.txt)
  and in the UCD section of [`THIRD_PARTY_NOTICES.md`](../THIRD_PARTY_NOTICES.md);
- `tools/check_notices.mjs` fails if any of the above disappears, or if
  the generator stops emitting the header (so regeneration cannot drop
  the notice).

Consistency is checkable, not just asserted: the ranges match
`https://www.unicode.org/Public/17.0.0/ucd/Scripts.txt` (e.g. `Beria_Erfe`
= `16EA0..16EB8`, `16EBB..16ED3`), and regenerating with Go 1.27
reproduces the committed range pairs unchanged. Go's own `unicode`
tables are the intermediate; the underlying data rights are Unicode's.

## Where the terms live

- [LICENSE](../LICENSE) — Apache-2.0, mbel's own outbound license.
- [LICENSE-UNICODE.txt](../LICENSE-UNICODE.txt) — Unicode License V3,
  for the UCD range tables.
- [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md) — upstream
  copyrights, full MIT + Unicode V3 text, per-file covered material.
- [README](../README.mbt.md#license-and-third-party-notices) — the
  short pointer for users of the published package.
