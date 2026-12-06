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

## expr-lang/expr — reimplementation, plus two transcribed fixtures

Only two files are transcriptions of upstream material, because only
these reproduce upstream content verbatim:

| File | Upstream | Why covered |
| --- | --- | --- |
| `expr_test/want_table_test.mbt` | `expr_test.go` `TestExpr` want table | the expression/expected-value rows are the fixture |
| `expr_test/checker_ok_test.mbt` | `checker/checker_test.go` `TestCheck` | the "must compile cleanly" rows are the fixture |

Everything else on the expr surface is an original MoonBit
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
and the matching upstream copyright, and any file whose header declares
itself a Jexl port must appear in the covered table. If a file ever moves
from category 2 to category 1 — for example a builtin is replaced by a
direct transcription of `builtin.go` — it must be added to the covered
table and the notices with it.

## Open item (flagged, not decided)

`evaluator/unicode_classes.mbt` is generated from Go's `unicode` package
tables (`tools/unicode_oracle`) so that `\p{…}` agrees with Go's regexp
by construction. The tables originate in the Unicode Character Database;
whether the file should carry a Unicode/Go attribution in
`THIRD_PARTY_NOTICES.md` is a decision for a license review, not a
code change. It is listed here so the question is not lost.

## Where the terms live

- [LICENSE](../LICENSE) — Apache-2.0, mbel's own outbound license.
- [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md) — upstream
  copyrights, full MIT text, per-file covered material.
- [README](../README.mbt.md#license-and-third-party-notices) — the
  short pointer for users of the published package.
