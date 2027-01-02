#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
// Generates the Rust crate parity fixture from the JS host artifact.
//
// The fixture records the raw output of playground/mbel.wasm (wasm-gc +
// js-string builtins, the artifact browsers/Node hosts use) for a corpus of
// stateless C-ABI calls. crates/mbel-wasmtime/tests/embedding.rs replays the
// same corpus through the Rust crate on playground/mbel-cabi.wasm and compares
// success strings byte-for-byte and error envelopes field-for-field.
//
// Usage:
//   node tools/gen_rust_parity_cases.mjs           # regenerate fixture
//   node tools/gen_rust_parity_cases.mjs --check   # fail if fixture is stale

import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const fixturePath = resolve(root, 'crates/mbel-wasmtime/tests/fixtures/parity.json');

const manifest = JSON.parse(readFileSync(resolve(root, 'playground/mbel.abi.json'), 'utf8'));
const bytes = readFileSync(resolve(root, 'playground/mbel.wasm'));
const module = await WebAssembly.compile(bytes, {
  builtins: ['js-string'],
  importedStringConstants: '_',
});
const instance = await WebAssembly.instantiate(module, {
  // JS hosts return Unix milliseconds as BigInt for this i64 import.
  __moonbit_time_unstable: { now: () => BigInt(Date.now()) },
});
const exports = instance.exports;

const funcs =
  '{"version":1,"functions":[{"name":"fee","params":["amount"],"body":"amount * 2 + 1"}]}';

const cases = [
  // stateless evaluation, both engines
  { id: 'eval-int-walk', function: 'eval_expr', args: ['1 + 2', '{}', 'walk'] },
  { id: 'eval-int-vm', function: 'eval_expr', args: ['1 + 2', '{}', 'vm'] },
  { id: 'eval-float-division', function: 'eval_expr', args: ['1 / 2', '{}', 'walk'] },
  { id: 'eval-type-int', function: 'eval_expr', args: ['type(1)', '{}', 'walk'] },
  { id: 'eval-type-float', function: 'eval_expr', args: ['type(1.0)', '{}', 'walk'] },
  { id: 'eval-unicode-literal', function: 'eval_expr', args: ['"a😀"', '{}', 'walk'] },
  {
    id: 'eval-unicode-env-equality',
    function: 'eval_expr',
    args: ['s == "a😀"', '{"s":"a😀"}', 'walk'],
  },
  {
    id: 'eval-unicode-env-roundtrip',
    function: 'eval_expr',
    args: ['s', '{"s":"😀中a"}', 'walk'],
  },
  {
    id: 'eval-unicode-env-length',
    function: 'eval_expr',
    args: ['len(s)', '{"s":"a😀"}', 'walk'],
  },
  { id: 'eval-array-vm', function: 'eval_expr', args: ['x', '{"x":[1,2,3]}', 'vm'] },
  {
    id: 'eval-object-walk',
    function: 'eval_expr',
    args: ['x', '{"x":{"a":1,"b":"z"}}', 'walk'],
  },
  { id: 'eval-runtime-type-error', function: 'eval_expr', args: ['1 + "a"', '{}', 'walk'] },
  { id: 'eval-parse-syntax-error', function: 'eval_expr', args: ['1 +', '{}', 'walk'] },
  { id: 'eval-env-json-error', function: 'eval_expr', args: ['1', '{bad', 'walk'] },

  // checked mode
  { id: 'checked-type-error', function: 'eval_checked', args: ['1 + "a"', '{}', 'walk'] },
  { id: 'checked-unknown-name', function: 'eval_checked', args: ['x + 1', '{}', 'walk'] },
  { id: 'checked-ok-vm', function: 'eval_checked', args: ['1 + 2', '{}', 'vm'] },

  // legacy dialect
  { id: 'jexl-walk', function: 'eval_jexl', args: ['1 + 2', '{}', 'walk'] },
  { id: 'jexl-vm', function: 'eval_jexl', args: ['1 + 2', '{}', 'vm'] },

  // per-call limits
  {
    id: 'limits-steps',
    function: 'eval_with_limits',
    args: ['[1,2,3,4,5] | map(# * 2)', '{}', 'walk', '{"maxSteps":1}'],
  },
  {
    id: 'limits-nodes',
    function: 'eval_with_limits',
    args: ['1 + 2', '{}', 'walk', '{"maxNodes":1}'],
  },
  {
    id: 'limits-raise-rejected',
    function: 'eval_with_limits',
    args: ['1 + 2', '{}', 'walk', '{"maxSteps":1000001}'],
  },
  {
    id: 'limits-raise-allowed',
    function: 'eval_with_limits',
    args: ['1 + 2', '{}', 'walk', '{"maxSteps":1000001,"allowRaise":true}'],
  },

  // expression-defined functions
  { id: 'describe-functions', function: 'describe_functions', args: [funcs] },
  {
    id: 'functions-checked-walk',
    function: 'eval_with_functions',
    args: ['fee(amount)', '{"amount":20}', funcs, 'checked', 'walk'],
  },
  {
    id: 'functions-eval-vm',
    function: 'eval_with_functions',
    args: ['fee(21)', '{}', funcs, 'eval', 'vm'],
  },
  {
    id: 'functions-unknown-checked',
    function: 'eval_with_functions',
    args: ['nope(1)', '{}', funcs, 'checked', 'walk'],
  },

  // introspection and diagnostics
  { id: 'describe-abi', function: 'describe_abi', args: [] },
  { id: 'abi-layout', function: 'abi_layout', args: [] },
  { id: 'dump-ast', function: 'dump_ast', args: ['1 + 2'] },
  { id: 'disassemble', function: 'disassemble', args: ['1 + 2', '{}'] },
];

const fixture = {
  description:
    'Raw JS-host outputs for Rust crate parity: playground/mbel.wasm (wasm-gc + js-string) under Node 24.',
  generatedBy: 'tools/gen_rust_parity_cases.mjs',
  engineVersion: manifest.engineVersion,
  cases: cases.map((entry) => ({
    ...entry,
    output: String(exports[entry.function](...entry.args)),
  })),
};

const text = `${JSON.stringify(fixture, null, 2)}\n`;
if (process.argv.includes('--check')) {
  let current = '';
  try {
    current = readFileSync(fixturePath, 'utf8');
  } catch {
    console.error(`parity fixture missing: ${fixturePath}`);
    process.exit(1);
  }
  if (current !== text) {
    console.error('rust parity fixture is stale; run node tools/gen_rust_parity_cases.mjs');
    process.exit(1);
  }
  console.log(`parity fixture OK (${fixture.cases.length} cases, engine ${manifest.engineVersion})`);
} else {
  writeFileSync(fixturePath, text);
  console.log(`wrote ${fixturePath} (${fixture.cases.length} cases, engine ${manifest.engineVersion})`);
}
