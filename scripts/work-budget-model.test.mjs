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
    'a || c', 'a || b[0]', 'a || unsupported(a)',
    'a || (b', 'a || b trailing',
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
  assert.ok(a.generatedScenarios > 3072);
  assert.ok(a.normativeScenarios > 50);
  assert.equal(a.scenarios, a.generatedScenarios + a.normativeScenarios);
  const expressions = new Set(a.probes.map(c => c.expression));
  for (const operator of ['&&', '||', '|', '!']) {
    assert.ok([...expressions].some(source => source.includes(operator)), operator);
  }
  assert.ok([...expressions].some(source =>
    source.includes('contains(') && /&&|\|\||==|!=/.test(source)));
  for (const name of ['not_null', 'type', 'length']) {
    assert.ok([...expressions].some(source => source.includes(name + '(')), name);
  }
  const coverageNames = ['andTaken', 'andSkipped', 'orTaken', 'orSkipped',
    'pipes', 'negations', 'booleanResults', 'valueResults', 'invalidType',
    'notNullCalls', 'notNullFound', 'notNullAllNull', 'typeCalls',
    'lengthString', 'lengthArray', 'lengthObject', 'lengthInvalid', 'eagerArgumentErrors',
    'arityErrors', 'invalidArity'];
  assert.deepEqual(Object.keys(a.coverage).sort(), coverageNames.sort());
  for (const [name, count] of Object.entries(a.coverage)) {
    assert.ok(Number.isSafeInteger(count) && count > 0, name);
  }
  const resultCounts = {booleanResults: 0, valueResults: 0, invalidType: 0, invalidArity: 0};
  for (let i = 1; i < a.probes.length; i += 3) {
    const expected = a.probes[i].expected;
    if (Object.hasOwn(expected, 'result')) {
      resultCounts[typeof expected.result === 'boolean' ? 'booleanResults' : 'valueResults']++;
    } else {
      assert.ok(['invalid_type', 'invalid_arity'].includes(expected.code));
      resultCounts[expected.code === 'invalid_type' ? 'invalidType' : 'invalidArity']++;
    }
  }
  for (const [name, count] of Object.entries(resultCounts)) assert.equal(a.coverage[name], count, name);
  assert.equal(Object.values(resultCounts).reduce((total, count) => total + count, 0), a.scenarios);
  const abortedNotNull = a.coverage.notNullCalls - a.coverage.notNullFound - a.coverage.notNullAllNull;
  assert.ok(abortedNotNull >= 0 && abortedNotNull <= a.coverage.eagerArgumentErrors + a.coverage.arityErrors);
  assert.ok(a.coverage.lengthInvalid <= a.coverage.invalidType);
  assert.equal(a.coverage.arityErrors, a.coverage.invalidArity);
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


test('not_null keeps false, zero, empty strings and containers but still visits every argument', () => {
  for (const a of [false, 0, -0, '', [], {}]) {
    assert.deepEqual(model('not_null(a,b,a)', {a, b: 'fallback'}),
      {required: 4, result: a === 0 ? 0 : a});
  }
  assert.deepEqual(model('not_null(a)', {a: null, b: 1}), {required: 2, result: null});
  assert.deepEqual(model('not_null(a,b)', {a: null, b: null}), {required: 3, result: null});
  assert.deepEqual(model('not_null(a,b,@)', {a: null, b: null}),
    {required: 4, result: {a: null, b: null}});
  assert.deepEqual(model('not_null(a,length(b))', {a: false, b: '月😀'}),
    {required: 6, result: false});
});

test('type classifies all JSON values without charging for their contents', () => {
  for (const [a, expected] of [
    [null, 'null'], [false, 'boolean'], [true, 'boolean'], [0, 'number'],
    [-0, 'number'], [1.25, 'number'], ['月😀', 'string'],
    [Array(2000).fill('😀'), 'array'], [{a: [null], b: {nested: '😀'}}, 'object'],
  ]) assert.deepEqual(model('type(a)', {a, b: null}), {required: 2, result: expected});
  assert.deepEqual(model('type(@)', {a: null, b: false}), {required: 2, result: 'object'});
  assert.deepEqual(model('type(not_null(a,b))', {a: 0, b: 'fallback'}),
    {required: 4, result: 'number'});
  assert.deepEqual(model('length(type(a))', {a: {}, b: null}), {required: 9, result: 6});
});

test('length charges Unicode scalar visits rather than UTF-16 units or graphemes', () => {
  for (const [a, count] of [
    ['', 0], ['😀', 1], ['月😀', 2], ['é', 1], ['e\u0301', 2],
    ['\0', 1], ['月😀e\u0301\0', 5], ['\udbff\udfff', 1],
  ]) {
    const required = 2 + count;
    assert.deepEqual(model('length(a)', {a, b: null}), {required, result: count});
    assert.deepEqual(probe('length(a)', {a, b: null}, required - 1).expected,
      {code: 'limit_exceeded'});
    assert.deepEqual(probe('length(a)', {a, b: null}, required).expected, {result: count});
  }
  assert.deepEqual(model('length(a) == length(b)', {a: '😀', b: '月'}),
    {required: 8, result: true});
  assert.deepEqual(model('length(a) == length(b)', {a: 'é', b: 'e\u0301'}),
    {required: 9, result: false});
  for (const a of ['\ud800', '\udfff', 'x\ud800y']) {
    assert.throws(() => model('length(a)', {a, b: null}), /well-formed UTF-16/);
  }
});

test('length counts container members without visiting values or charging key units', () => {
  const object = Object.fromEntries([['😀', [null]], ['e\u0301', {}], ['\0', 'long'], ['__proto__', false]]);
  for (const [a, result] of [[[], 0], [Array(2000).fill('😀'), 2000], [{}, 0], [object, 4]]) {
    assert.deepEqual(model('length(a)', {a, b: null}), {required: 2, result});
  }
  for (const a of [null, true, false, 0, 1.25]) {
    assert.deepEqual(model('length(a)', {a, b: null}), {required: 2, code: 'invalid_type'});
    assert.deepEqual(probe('length(a)', {a, b: null}, 1).expected, {code: 'limit_exceeded'});
    assert.deepEqual(probe('length(a)', {a, b: null}, 2).expected, {code: 'invalid_type'});
  }
});

test('eager function arguments preserve first errors and later argument work before type checks', () => {
  // The first non-null operand does not suppress a later argument error.
  assert.deepEqual(model('not_null(a,length(b))', {a: 0, b: null}),
    {required: 4, code: 'invalid_type'});
  // A failure in the first argument prevents all subsequent argument visits.
  assert.deepEqual(model('not_null(length(a),length(b),contains(a,b))', {a: 0, b: '月😀'}),
    {required: 3, code: 'invalid_type'});
  // The successful middle argument is fully charged before the last argument fails.
  assert.deepEqual(model('not_null(a,length(b),length(a))', {a: 0, b: '月😀'}),
    {required: 8, code: 'invalid_type'});
  // contains validates its numeric subject only after evaluating length(b).
  const data = {a: 0, b: '月😀'};
  assert.deepEqual(model('contains(a,length(b))', data), {required: 6, code: 'invalid_type'});
  assert.deepEqual(probe('contains(a,length(b))', data, 5).expected, {code: 'limit_exceeded'});
  assert.deepEqual(probe('contains(a,length(b))', data, 6).expected, {code: 'invalid_type'});
  assert.deepEqual(model('type(length(a))', {a: false, b: []}),
    {required: 3, code: 'invalid_type'});
});

test('typed functions compose with pipe contexts and logical short circuits', () => {
  assert.deepEqual(model('a | length(@)', {a: '😀e\u0301\0', b: false}),
    {required: 8, result: 4});
  assert.deepEqual(model('a | type(b)', {a: {b: []}, b: false}),
    {required: 4, result: 'array'});
  assert.deepEqual(model('a | not_null(b,@)', {a: {b: null}, b: 'outer'}),
    {required: 5, result: {b: null}});
  assert.deepEqual(model('not_null(a,b) | length(@)', {a: '', b: '月😀'}),
    {required: 6, result: 0});
  assert.deepEqual(model('not_null(a,b) | length(@)', {a: null, b: '月😀'}),
    {required: 8, result: 2});
  assert.deepEqual(model('length(a) && length(b)', {a: [], b: '😀'}),
    {required: 6, result: 1});
  assert.deepEqual(model('type(length(a)) || contains(a,b)', {a: [], b: 0}),
    {required: 4, result: 'number'});
  assert.deepEqual(model('a || not_null(length(b),a)', {a: 0, b: null}),
    {required: 2, result: 0});
});

test('typed calls reject malformed complete syntax even in skipped branches', () => {
  for (const expression of [
    'not_null(a,)', 'not_null(,a)', 'not_null(a b)',
    'length(a))', 'type(a) b', 'not_null(a,,b)', 'typex(a)',
    'a || not_null(a,unsupported(b))', 'a || type(length(a,))',
  ]) assert.throws(() => model(expression, {a: true, b: null}), expression);
  assert.deepEqual(model('not_null(\n a ,\t type(b)\r\n)', {a: null, b: []}),
    {required: 4, result: 'array'});
  const many = 'not_null(' + Array(24).fill('a').join(',') + ')';
  assert.deepEqual(model(many, {a: false, b: null}), {required: 25, result: false});
});

test('function arity is checked after entered arguments and skipped calls are harmless', () => {
  const data = {a: [], b: null};
  for (const [expression, required] of [
    ['contains()', 1], ['contains(a)', 2], ['contains(a,b,a)', 4],
    ['type()', 1], ['type(a,b)', 3], ['length()', 1], ['length(a,b)', 3], ['not_null()', 1],
  ]) {
    assert.deepEqual(model(expression, data), {required, code: 'invalid_arity'}, expression);
    assert.deepEqual(probe(expression, data, required).expected, {code: 'invalid_arity'}, expression);
    if (required > 1) {
      assert.deepEqual(probe(expression, data, required - 1).expected, {code: 'limit_exceeded'}, expression);
    }
  }
  assert.deepEqual(model('a || length()', {a: 0, b: null}), {required: 2, result: 0});
  assert.deepEqual(model('a || length()', {a: {}, b: null}), {required: 3, code: 'invalid_arity'});
  assert.deepEqual(model('a && type(a,b)', {a: false, b: null}), {required: 2, result: false});
  assert.deepEqual(model('not_null(a,length())', {a: 0, b: null}),
    {required: 3, code: 'invalid_arity'});
  const nestedType = {a: [], b: null};
  assert.deepEqual(model('length(a,length(b))', nestedType), {required: 4, code: 'invalid_type'});
  assert.deepEqual(probe('length(a,length(b))', nestedType, 3).expected, {code: 'limit_exceeded'});
  assert.deepEqual(probe('length(a,length(b))', nestedType, 4).expected, {code: 'invalid_type'});
  assert.deepEqual(model('length(a,length(b))', {a: [], b: '😀'}),
    {required: 5, code: 'invalid_arity'});
  assert.deepEqual(model('type(length(),a)', data), {required: 2, code: 'invalid_arity'});
});
