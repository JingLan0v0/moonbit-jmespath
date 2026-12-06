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

test('logical expressions return JSON operands and treat zero as truthy', () => {
  const value = {key: [null, false, 0, '月😀']};
  for (const a of [null, false, '', [], {}]) {
    assert.deepEqual(model('a || b', {a, b: value}), {required: 3, result: value});
    assert.deepEqual(model('a && b', {a, b: value}), {required: 2, result: a});
  }
  for (const a of [0, -0, 1, 'x', [null], {x: null}]) {
    assert.deepEqual(model('a || b', {a, b: value}), {required: 2, result: a === 0 ? 0 : a});
    assert.deepEqual(model('a && b', {a, b: value}), {required: 3, result: value});
  }
});

test('the independent model normalizes negative zero as the JSON wire does', () => {
  assert.deepEqual(model('a || b', {a: -0, b: 'fallback'}), {required: 2, result: 0});
  assert.deepEqual(probe('a || b', {a: -0, b: 'fallback'}, 2).expected, {result: 0});
  assert.deepEqual(model('a | @', {a: {value: [-0]}, b: null}),
    {required: 3, result: {value: [0]}});
});

test('short-circuiting skips invalid types but entered calls charge their visits', () => {
  assert.deepEqual(model('a || contains(a,b)', {a: 0, b: []}), {required: 2, result: 0});
  assert.deepEqual(model('a && contains(a,b)', {a: false, b: 0}), {required: 2, result: false});
  assert.deepEqual(model('a && contains(a,b)', {a: 0, b: []}), {required: 5, code: 'invalid_type'});
  assert.deepEqual(probe('a && contains(a,b)', {a: 0, b: []}, 4).expected, {code: 'limit_exceeded'});
  assert.deepEqual(probe('a && contains(a,b)', {a: 0, b: []}, 5).expected, {code: 'invalid_type'});
  assert.deepEqual(model('contains(a,b) || a', {a: [], b: 0}), {required: 5, result: []});
});

test('pipes rebind fields and current input to the complete left result', () => {
  const root = {a: {a: [], b: {answer: 7}}, b: 'wrong-root-value'};
  assert.deepEqual(model('a | b', root), {required: 3, result: {answer: 7}});
  assert.deepEqual(model('a | @', root), {required: 3, result: root.a});
  assert.deepEqual(model('a | (a || b)', root), {required: 5, result: {answer: 7}});
  assert.deepEqual(model('(a || b) | a', {a: false, b: {a: 'pipe'}}), {required: 5, result: 'pipe'});
  assert.deepEqual(model('a | (a == b)', {a: {a: '月😀', b: '月😀'}, b: null}),
    {required: 9, result: true});
  assert.deepEqual(model('a | contains(a,b)', {a: {a: [1,2], b: 2}, b: false}),
    {required: 9, result: true});
});

test('not and comparison precedence charge Unicode comparison work', () => {
  assert.deepEqual(model('!a', {a: {}, b: false}), {required: 2, result: true});
  assert.deepEqual(model('!!a', {a: 0, b: false}), {required: 3, result: true});
  assert.deepEqual(model('!a == b', {a: 0, b: false}), {required: 5, result: true});
  assert.deepEqual(model('!(a == b)', {a: '月😀', b: '月😀'}), {required: 8, result: false});
  assert.deepEqual(model('a || b && !a', {a: false, b: 0}), {required: 6, result: true});
});

test('nested membership composes equality work and preserves short-circuit costs', () => {
  assert.deepEqual(model('contains(a,a == b)', {a: [true], b: [true]}),
    {required: 9, result: true});
  assert.deepEqual(model('contains(a,b) == contains(b,a)', {a: [1], b: [1]}),
    {required: 12, result: true});
  assert.deepEqual(model('contains(a,b) && (a != b)', {a: [1,2], b: 2}),
    {required: 12, result: true});
  assert.deepEqual(model('contains(a,b) && (a != b)', {a: [], b: 2}),
    {required: 4, result: false});
  assert.deepEqual(model('contains(a,b || @)', {a: ['x'], b: false}),
    {required: 7, result: false});
});

test('the complete bounded grammar is checked before short-circuit evaluation', () => {
  const data = {a: true, b: false};
  for (const source of [
    'a || c', 'a || b[0]', 'a || unsupported(a)', 'a || contains(a)',
    'a || contains(a,b,b)', 'a || (b', 'a || b trailing',
    ' '.repeat(513) + 'a',
    '('.repeat(65) + 'a' + ')'.repeat(65),
    'a || '.repeat(65) + 'b',
  ]) {
    assert.throws(() => model(source, data), source);
  }
  assert.throws(() => model('a || b', {a: true, b: Infinity}));
  assert.throws(() => model('a || b', {a: true, b: false, extra: 1}));
  let extra = null;
  for (let depth = 0; depth < 257; depth++) extra = [extra];
  assert.throws(() => probe('a == b', {a: 1, b: 1, extra}, 4));
  assert.throws(() => model('a || b', Object.assign(Object.create({a: true}), {b: false})));
});

test('seeded corpus and three boundary probes are reproducible', () => {
  const a = buildCases(), b = buildCases();
  assert.ok(a.generatedScenarios > 1024);
  assert.ok(a.normativeScenarios >= 19);
  assert.equal(a.scenarios, a.generatedScenarios + a.normativeScenarios);
  const expressions = new Set(a.probes.map(c => c.expression));
  for (const operator of ['&&', '||', '|', '!']) {
    assert.ok([...expressions].some(source => source.includes(operator)), operator);
  }
  assert.ok([...expressions].some(source =>
    source.includes('contains(') && /&&|\|\||==|!=/.test(source)));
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

test('model strings and keys use well-formed Unicode like the JSON transport', () => {
  for (const bad of ['\ud800', '\udfff', 'x\ud800y', '\udfff\ud800']) {
    assert.throws(() => model('contains(a,b)', {a: bad, b: ''}));
    assert.throws(() => model('a || b', {a: true, b: Object.fromEntries([[bad, 0]])}));
  }
  assert.deepEqual(model('contains(a,b)', {a: '月😀', b: '😀'}), {required: 3, result: true});
  const object = Object.fromEntries([['月😀', [0, false]]]);
  assert.deepEqual(model('a && b', {a: true, b: object}), {required: 3, result: object});
});
