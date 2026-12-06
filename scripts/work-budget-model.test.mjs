import assert from 'node:assert/strict';
import test from 'node:test';
import {canonical, equalityWork, model, probe, buildCases} from './lib/work-budget-model.mjs';
test('canonical JSON separates types and ignores object member order', () => {
  assert.notEqual(canonical(false), canonical(0));
  assert.equal(canonical(-0), canonical(0));
  assert.equal(canonical({x: 1, y: []}), canonical({y: [], x: 1}));
  assert.notEqual(canonical('é'), canonical('e\u0301'));
});
test('work visits stop at array mismatches and length changes', () => {
  assert.equal(equalityWork([1, 2], [1, 2]), 3);
  assert.equal(equalityWork([1, 'late'.repeat(1000)], [0, 'late'.repeat(1000)]), 2);
  assert.equal(equalityWork([1], [1, 2]), 1);
});
test('missing keys charge left UTF-16 units, including zero', () => {
  assert.equal(model('a == b', {a: {'月😀': 0}, b: {x: 0}}).required, 7);
  assert.equal(model('b == a', {a: {'月😀': 0}, b: {x: 0}}).required, 5);
  assert.equal(model('a == b', {a: {'': 0}, b: {x: 0}}).required, 4);
});
test('special and integer-index keys follow actual wire order', () => {
  const a = Object.fromEntries([['10', 1], ['2', 0]]);
  const b = Object.fromEntries([['10', 1], ['2', 1]]);
  assert.deepEqual(Object.keys(JSON.parse(JSON.stringify(a))), ['2', '10']);
  assert.equal(model('a == b', {a, b}).required, 6);
  const own = Object.fromEntries([['__proto__', null]]);
  assert.equal(model('a == b', {a: own, b: own}).required, 14);
  assert.equal(model('a == b', {a: own, b: {x: null}}).result, false);
});
test('membership and invalid types retain the three AST visit threshold', () => {
  assert.deepEqual(model('contains(a,b)', {a: [[1, 2], [3, 4]], b: [3, 4]}), {required: 10, result: true});
  assert.deepEqual(model('contains(a,b)', {a: [], b: null}), {required: 3, result: false});
  assert.equal(probe('contains(a,b)', {a: {}, b: 0}, 2).expected.code, 'limit_exceeded');
  assert.equal(probe('contains(a,b)', {a: {}, b: 0}, 3).expected.code, 'invalid_type');
});
test('replay model rejects non-finite or unsupported values before serialization', () => {
  assert.throws(() => probe('a == b', {a: Infinity, b: null}, 4), /finite/);
  assert.throws(() => probe('a == b', {a: undefined, b: null}, 4), /JSON model value/);
  assert.throws(() => probe('a == b', {a: Array(8192).fill(null), b: null}, 4), /depth\/node/);
  let deep = 0;
  for (let i=0; i<129; i++) deep=[deep];
  assert.throws(() => probe('a == b', {a: deep, b: 0}, 4), /depth\/node/);
});
test('seeded corpus and three boundary probes are reproducible', () => {
  const a = buildCases(), b = buildCases();
  assert.equal(a.generatedScenarios, 1024);
  assert.equal(a.probes.length, a.scenarios * 3);
  assert.equal(a.corpusHash, b.corpusHash);
  assert.deepEqual(a, b);
  for (let i = 0; i < a.probes.length; i += 3) {
    const [lo, at, hi] = a.probes.slice(i, i + 3);
    assert.equal(lo.budget + 1, at.budget);
    assert.equal(at.budget + 1, hi.budget);
    assert.equal(lo.expected.code, 'limit_exceeded');
    assert.deepEqual(at.expected, hi.expected);
  }
});
