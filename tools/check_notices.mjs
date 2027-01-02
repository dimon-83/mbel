#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
// Verifies the third-party attribution contract (Jexl + expr-lang).
//
// The ported files are dual-licensed (Apache-2.0 AND MIT) because they
// combine mbel's own work with MIT material. That only stays true if:
//   1. LICENSE is the Apache-2.0 text;
//   2. THIRD_PARTY_NOTICES.md carries each upstream copyright line and the
//      full MIT grant (Apache-2.0 §4(c) requires retaining them);
//   3. every file the notices list as covered carries the SPDX identifier
//      and the matching upstream copyright line in its header.
//
// Usage: node tools/check_notices.mjs

import { readFileSync, existsSync, readdirSync } from 'node:fs';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');

function fail(message) {
  console.error(`notice check failed: ${message}`);
  process.exit(1);
}

const read = (rel) => {
  const path = resolve(root, rel);
  if (!existsSync(path)) fail(`missing ${rel}`);
  return readFileSync(path, 'utf8');
};

const license = read('LICENSE');
if (!license.includes('Apache License') || !license.includes('Version 2.0')) {
  fail('LICENSE is not the Apache-2.0 text');
}

const notices = read('THIRD_PARTY_NOTICES.md');

// The MIT grant is what §4(c) says must survive redistribution.
const MIT_GRANT = [
  'Permission is hereby granted, free of charge',
  'The above copyright notice and this permission notice shall be included',
  'THE SOFTWARE IS PROVIDED "AS IS"',
];
for (const line of MIT_GRANT) {
  if (!notices.includes(line)) {
    fail(`THIRD_PARTY_NOTICES.md lacks the MIT grant line "${line}"`);
  }
}

// Walk the notices section by section: each `## <project>` block declares a
// copyright line and (optionally) a covered-material table of repo files.
const SECTIONS = {
  'expr-lang/expr': {
    url: 'https://github.com/expr-lang/expr',
    copyright: 'Copyright (c) 2018 Anton Medvedev',
  },
  'TomFrost/Jexl': {
    url: 'https://github.com/TomFrost/Jexl',
    copyright: 'Copyright (c) 2020 Tom Shawver',
  },
};

const seen = new Set();
const covered = []; // { path, copyright }
let current = null;
for (const line of notices.split('\n')) {
  const heading = line.match(/^##\s+(.+?)\s*$/);
  if (heading) {
    current = SECTIONS[heading[1]] ? { key: heading[1], ...SECTIONS[heading[1]] } : null;
    if (current) seen.add(heading[1]);
    continue;
  }
  if (!current) continue;
  // Covered rows look like: | [`file`](file) | upstream | content |
  const row = line.match(/^\|\s*\[`([^`]+)`\]\(([^)]+)\)/);
  if (row) covered.push({ path: row[1], copyright: current.copyright });
}

for (const [name, item] of Object.entries(SECTIONS)) {
  if (!seen.has(name)) fail(`THIRD_PARTY_NOTICES.md lacks the ${name} section`);
  if (!notices.includes(item.url)) fail(`THIRD_PARTY_NOTICES.md lacks ${item.url}`);
  if (!notices.includes(item.copyright)) {
    fail(`THIRD_PARTY_NOTICES.md lacks "${item.copyright}"`);
  }
}

if (covered.length === 0) fail('THIRD_PARTY_NOTICES.md lists no covered files');
const coveredPaths = new Set(covered.map((entry) => entry.path));

// These rows are the attribution contract. Dropping one of them (or
// reclassifying it as original work) would silently remove the MIT grant
// that applies to it; a deliberate change belongs in this list too.
const REQUIRED_COVERED = [
  'expr_test/want_table_test.mbt',
  'expr_test/checker_ok_test.mbt',
  'expr_test/parse_want_data_test.mbt',
  'expr_test/parse_want_test.mbt',
  'tools/parse_corpus.txt',
  'expr_test/optimizer_sample_data_test.mbt',
  'tools/time_oracle/main.go',
  'ast/ast.mbt',
  'engine/engine.mbt',
  'engine/expression.mbt',
  'lexer/lexer.mbt',
  'grammar/grammar.mbt',
  'parser/parser.mbt',
  'evaluator/evaluator.mbt',
  'evaluator/semantics.mbt',
  'engine_test/engine_test.mbt',
  'lexer_test/lexer_test.mbt',
  'parser_test/parser_test.mbt',
  'evaluator_test/evaluator_test.mbt',
];
for (const rel of REQUIRED_COVERED) {
  if (!coveredPaths.has(rel)) {
    fail(`${rel} must be listed in the covered-material tables of THIRD_PARTY_NOTICES.md`);
  }
}

// Generators must keep emitting the SPDX header into the fixtures they
// rewrite; otherwise regeneration silently turns covered material back
// into Apache-only files.
const GENERATOR_OUTPUT_HEADERS = [
  {
    script: 'tools/gen_parse_mbt.py',
    headers: [
      'SPDX-License-Identifier: Apache-2.0 AND MIT',
      'SPDX-FileCopyrightText: 2018 Anton Medvedev',
    ],
  },
  {
    script: 'tools/gen_optimizer_sample.py',
    headers: [
      'SPDX-License-Identifier: Apache-2.0 AND MIT',
      'SPDX-FileCopyrightText: 2018 Anton Medvedev',
    ],
  },
  {
    script: 'tools/gen_time_mbt.py',
    headers: ['SPDX-License-Identifier: Apache-2.0'],
  },
  {
    script: 'tools/gen_regex_mbt.py',
    headers: ['SPDX-License-Identifier: Apache-2.0'],
  },
  {
    script: 'tools/gen_corpus_mbt.py',
    headers: ['SPDX-License-Identifier: Apache-2.0'],
  },
];
for (const { script, headers } of GENERATOR_OUTPUT_HEADERS) {
  const body = read(script);
  for (const header of headers) {
    if (!body.includes(header)) {
      fail(`${script} no longer emits "${header}" into its generated fixture`);
    }
  }
}

// README.md is a symlink to README.mbt.md and points at the Jexl section
// by its line number. Derive that line from the notices so an edit above
// the Jexl heading cannot silently retarget the pointer.
const readme = read('README.mbt.md');
const noticeLines = notices.split('\n');
const jexlLine = noticeLines.findIndex((line) => /^##\s+TomFrost\/Jexl\s*$/.test(line));
if (jexlLine < 0) fail('THIRD_PARTY_NOTICES.md lacks the TomFrost/Jexl section heading');
const jexlPointer = `THIRD_PARTY_NOTICES.md:${jexlLine + 1}`;
if (!readme.includes(jexlPointer)) {
  fail(`README.mbt.md must point at ${jexlPointer} (the TomFrost/Jexl section)`);
}
if (!readme.includes('THIRD_PARTY_NOTICES.md#tomfrostjexl')) {
  fail('README.mbt.md must link THIRD_PARTY_NOTICES.md#tomfrostjexl');
}
// The README must also point at the derived-vs-rewritten boundary note,
// which is what explains why only some files are dual licensed.
if (!readme.includes('docs/license-notes.md')) {
  fail('README.mbt.md must link docs/license-notes.md');
}
read('docs/license-notes.md');

// Every first-party code file carries an SPDX identifier, and every file
// whose header declares itself a Jexl port or an expr transcription must be
// in the covered table: that keeps a newly added port from shipping with
// only Apache-2.0.
const sourceFiles = [];
(function walk(dir) {
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    if (
      entry.name === '_build' ||
      entry.name === 'node_modules' ||
      entry.name === 'target' ||
      entry.name === 'architecture.html' ||
      entry.name === 'architecture-dialect-engine.html' ||
      (entry.name.startsWith('.') && entry.name !== '.githooks')
    ) {
      continue;
    }
    const full = join(dir, entry.name);
    if (entry.isDirectory()) walk(full);
    else if (/\.(mbt|js|mjs|ts|py|sh|go|rs|html)$/.test(entry.name) || entry.name === 'pre-commit') {
      sourceFiles.push(relative(root, full));
    }
  }
})(root);

for (const rel of sourceFiles) {
  const head = readFileSync(join(root, rel), 'utf8').split('\n').slice(0, 12).join('\n');
  if (!head.includes('SPDX-License-Identifier:')) {
    fail(`${rel} lacks an SPDX-License-Identifier in its header`);
  }
  const declaresTranscription =
    /ported from jexl/i.test(head) ||
    /transcribed from expr-lang\/expr/i.test(head) ||
    /reference expr optimizer test table/i.test(head) ||
    /upstream table's 105 inputs/i.test(head);
  if (declaresTranscription && !coveredPaths.has(rel)) {
    fail(`${rel} declares itself a third-party port/transcription but is not listed in THIRD_PARTY_NOTICES.md`);
  }
}

for (const { path: rel, copyright } of covered) {
  if (!existsSync(resolve(root, rel))) fail(`covered file ${rel} does not exist`);
  const head = read(rel).split('\n').slice(0, 6).join('\n');
  if (!head.includes('SPDX-License-Identifier: Apache-2.0 AND MIT')) {
    fail(`${rel} is covered material but lacks "SPDX-License-Identifier: Apache-2.0 AND MIT"`);
  }
  // SPDX-FileCopyrightText carries the upstream holder of that section
  // (the year included, e.g. "2020 Tom Shawver").
  const holder = copyright.replace(/^Copyright \(c\) /, '');
  if (!head.includes(`SPDX-FileCopyrightText: ${holder}`)) {
    fail(`${rel} lacks "SPDX-FileCopyrightText: ${holder}"`);
  }
}

// ---------------------------------------------------------------- Unicode data
// `evaluator/unicode_classes.mbt` transcribes UCD tables (general categories,
// Scripts.txt) as embedded in Go's unicode package. Unicode data is not MIT:
// it uses the Unicode License V3, which requires the copyright + permission
// notice to travel with copies (or with documentation). This block is the
// machine check that the notice actually ships and survives regeneration.
const UNICODE_NOTICE_LINES = [
  'UNICODE LICENSE V3',
  'Copyright © 1991-2026 Unicode, Inc.',
  'Permission is hereby granted, free of charge',
  'THE DATA FILES AND SOFTWARE ARE PROVIDED "AS IS"',
];
const unicodeLicense = read('LICENSE-UNICODE.txt');
for (const line of UNICODE_NOTICE_LINES) {
  if (!unicodeLicense.includes(line)) fail(`LICENSE-UNICODE.txt lacks "${line}"`);
}
if (!notices.includes('## Unicode Character Database (UCD)')) {
  fail('THIRD_PARTY_NOTICES.md lacks the Unicode Character Database section');
}
for (const line of UNICODE_NOTICE_LINES) {
  if (!notices.includes(line)) fail(`THIRD_PARTY_NOTICES.md lacks the Unicode notice line "${line}"`);
}
if (!notices.includes('Unicode-3.0')) fail('THIRD_PARTY_NOTICES.md must name SPDX Unicode-3.0');

const unicodeHead = read('evaluator/unicode_classes.mbt').split('\n').slice(0, 16).join('\n');
for (const required of [
  'SPDX-License-Identifier: Apache-2.0 AND Unicode-3.0',
  'SPDX-FileCopyrightText: 1991-2026 Unicode, Inc.',
  'Unicode License V3',
  'LICENSE-UNICODE.txt',
]) {
  if (!unicodeHead.includes(required)) fail(`evaluator/unicode_classes.mbt header lacks "${required}"`);
}
const unicodeOracle = read('tools/unicode_oracle/main.go');
for (const required of ['Unicode License V3', 'LICENSE-UNICODE.txt', 'Unicode-3.0']) {
  if (!unicodeOracle.includes(required)) fail(`tools/unicode_oracle/main.go does not preserve "${required}" in regenerated headers`);
}

console.log(
  `notices OK: LICENSE is Apache-2.0, ${Object.keys(SECTIONS).length} upstream MIT attributions, ${covered.length} covered files carry SPDX headers, ${sourceFiles.length} code files carry SPDX identifiers, Unicode V3 notice ships`,
);
