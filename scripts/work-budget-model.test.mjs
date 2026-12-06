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
  assert.ok(a.generatedScenarios > 6144);
  assert.ok(a.normativeScenarios > 103);
  assert.equal(a.generatedScenarios, 13312);
  assert.equal(a.normativeScenarios, 224);
  assert.equal(a.scenarios, 13536);
  assert.equal(a.probes.length, 40608);
  assert.equal(a.scenarios, a.generatedScenarios + a.normativeScenarios);
  const expressions = new Set(a.probes.map(c => c.expression));
  for (const operator of ['&&', '||', '|', '!']) {
    assert.ok([...expressions].some(source => source.includes(operator)), operator);
  }
  assert.ok([...expressions].some(source =>
    source.includes('contains(') && /&&|\|\||==|!=/.test(source)));
  for (const name of ['not_null', 'type', 'length', 'reverse', 'to_number', 'join', 'starts_with', 'ends_with']) {
    assert.ok([...expressions].some(source => source.includes(name + '(')), name);
  }
  const coverageNames = ['andTaken', 'andSkipped', 'orTaken', 'orSkipped',
    'pipes', 'negations', 'booleanResults', 'valueResults', 'invalidType',
    'notNullCalls', 'notNullFound', 'notNullAllNull', 'typeCalls',
    'lengthString', 'lengthArray', 'lengthObject', 'lengthInvalid', 'eagerArgumentErrors',
    'arityErrors', 'invalidArity', 'reverseString', 'reverseArray', 'reverseInvalid',
    'arrayElementsCopied', 'numberIdentity', 'numberRejectedType', 'numberStringValid',
    'numberStringInvalid', 'numberEarlyRejected', 'numberOverflow', 'numberScanScalars', 'invalidValue', 'joinCalls', 'joinStringResult',
    'joinArgumentInvalid', 'joinElementInvalid', 'joinElementsVisited', 'joinOutputUnits',
    'startsWithCalls', 'startsWithMatched', 'startsWithNotMatched', 'startsWithInvalid',
    'endsWithCalls', 'endsWithMatched', 'endsWithNotMatched', 'endsWithInvalid'];
  assert.deepEqual(Object.keys(a.coverage).sort(), coverageNames.sort());
  for (const [name, count] of Object.entries(a.coverage)) {
    assert.ok(Number.isSafeInteger(count) && count > 0, name);
  }
  const resultCounts = {booleanResults: 0, valueResults: 0, invalidType: 0, invalidArity: 0, invalidValue: 0};
  for (let i = 1; i < a.probes.length; i += 3) {
    const expected = a.probes[i].expected;
    if (Object.hasOwn(expected, 'result')) {
      resultCounts[typeof expected.result === 'boolean' ? 'booleanResults' : 'valueResults']++;
    } else {
      const errorCategory = {invalid_type: 'invalidType', invalid_arity: 'invalidArity', invalid_value: 'invalidValue'}[expected.code];
      assert.ok(errorCategory, expected.code);
      resultCounts[errorCategory]++;
    }
  }
  for (const [name, count] of Object.entries(resultCounts)) assert.equal(a.coverage[name], count, name);
  assert.equal(Object.values(resultCounts).reduce((total, count) => total + count, 0), a.scenarios);
  const abortedNotNull = a.coverage.notNullCalls - a.coverage.notNullFound - a.coverage.notNullAllNull;
  assert.ok(abortedNotNull >= 0 && abortedNotNull <= a.coverage.eagerArgumentErrors + a.coverage.arityErrors);
  assert.ok(a.coverage.lengthInvalid <= a.coverage.invalidType);
  assert.equal(a.coverage.arityErrors, a.coverage.invalidArity);
  assert.equal(a.coverage.numberOverflow, a.coverage.invalidValue);
  assert.ok(a.coverage.reverseInvalid <= a.coverage.invalidType);
  assert.ok(a.coverage.numberScanScalars >=
    a.coverage.numberStringValid + a.coverage.numberEarlyRejected + a.coverage.numberOverflow);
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
    ['reverse()', 1], ['reverse(a,b)', 3], ['to_number()', 1], ['to_number(a,b)', 3],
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


test('reverse preserves Unicode scalars while charging UTF-16 copy units', () => {
  for (const [a, required, result] of [
    ['', 2, ''], ['月', 3, '月'], ['😀', 4, '😀'], ['😀a', 5, 'a😀'],
    ['e\u0301', 4, '\u0301e'], ['\0', 3, '\0'],
    ['月😀e\u0301\0', 8, '\0\u0301e😀月'],
    ['👨‍👩‍👧‍👦', 13, '👦‍👧‍👩‍👨'],
  ]) {
    const data = {a, b: null};
    assert.deepEqual(model('reverse(a)', data), {required, result});
    assert.deepEqual(probe('reverse(a)', data, required - 1).expected, {code: 'limit_exceeded'});
    assert.deepEqual(probe('reverse(a)', data, required).expected, {result});
  }
});

test('reverse copies array order without corrupting subsequent argument aliases', () => {
  const a = [{nested: [1, 2]}, 0, '😀'];
  const original = JSON.parse(JSON.stringify(a));
  assert.deepEqual(model('reverse(a)', {a, b: null}),
    {required: 2, result: ['😀', 0, {nested: [1, 2]}]});
  assert.deepEqual(a, original);
  assert.deepEqual(model('reverse(reverse(a))', {a, b: null}), {required: 3, result: original});
  assert.deepEqual(model('not_null(reverse(a),reverse(a))', {a: [1, 2], b: null}),
    {required: 5, result: [2, 1]});
  assert.deepEqual(model('reverse(a) == a', {a: [1, 2], b: null}), {required: 6, result: false});
  assert.deepEqual(model('length(reverse(a))', {a, b: null}), {required: 3, result: 3});
  for (const a of [null, true, false, 0, 1.25, {}]) {
    assert.deepEqual(model('reverse(a)', {a, b: null}), {required: 2, code: 'invalid_type'});
  }
});

test('to_number converts strict finite JSON numbers and normalizes zero only at the result wire', () => {
  for (const [a, required, result] of [
    ['0', 3, 0], ['-0', 4, 0], ['-0.0', 6, 0], ['-0e-999', 9, 0],
    ['0.1', 5, 0.1], ['-2.5E-1', 9, -0.25], [' 1 ', 5, 1],
    ['\t-1.25e+2\r\n', 13, -125], ['1e-999', 8, 0], ['-1e-999', 9, 0],
    ['9007199254740993', 18, 9007199254740992],
  ]) {
    const data = {a, b: null};
    const actual = model('to_number(a)', data);
    assert.deepEqual(actual, {required, result});
    if (result === 0) assert.equal(Object.is(actual.result, -0), false);
    assert.deepEqual(probe('to_number(a)', data, required - 1).expected, {code: 'limit_exceeded'});
    assert.deepEqual(probe('to_number(a)', data, required).expected, {result});
  }
  for (const a of [0, -0, 1.25, -7]) {
    assert.deepEqual(model('to_number(a)', {a, b: null}), {required: 2, result: a === 0 ? 0 : a});
  }
  for (const a of [null, false, true, [], [1], {}, {x: 1}]) {
    assert.deepEqual(model('to_number(a)', {a, b: null}), {required: 2, result: null});
  }
  assert.deepEqual(model('to_number(a) || b', {a: '-0', b: 'fallback'}), {required: 5, result: 0});
});

test('to_number charges the first rejected scalar and leaves the remaining suffix unvisited', () => {
  for (const [a, required] of [
    ['😀999', 3], ['1😀999', 4], ['123x999', 6], ['1_000', 4],
    ['1e309x', 8], ['1e309😀', 8],
    ['1\0' + '9'.repeat(1000), 4], ['0x10', 4], ['١', 3],
    ['\v1', 3], ['\f1', 3], ['\u00a01', 3], ['\ufeff1', 3], ['\u20281', 3],
    ['Infinity', 3], ['NaN', 3], ['true', 3], ['null', 3], ['[1,2]', 3],
  ]) {
    const data = {a, b: null};
    assert.deepEqual(model('to_number(a)', data), {required, result: null});
    assert.deepEqual(probe('to_number(a)', data, required - 1).expected, {code: 'limit_exceeded'});
    assert.deepEqual(probe('to_number(a)', data, required).expected, {result: null});
  }
});

test('to_number scans the complete numeric alphabet before rejecting invalid JSON number grammar', () => {
  for (const a of ['', ' ', '\t\r\n ', '+1', '01', '.1', '1.', '-', '1e', '1e+', '--1', '1 2', '1\n2', 'e-1']) {
    // Every character here belongs to the scanner alphabet, even when the full
    // text is not a number. Empty text still visits the call and its operand.
    const required = 2 + a.length;
    assert.deepEqual(model('to_number(a)', {a, b: null}), {required, result: null});
    assert.deepEqual(probe('to_number(a)', {a, b: null}, required).expected, {result: null});
  }
});

test('numeric overflow is raised at its node before a parent can hide it or check arity', () => {
  for (const [a, required] of [['1e309', 7], ['-1e309', 8], ['1e9999', 8], [' 1e309 ', 9]]) {
    const data = {a, b: null};
    assert.deepEqual(model('to_number(a)', data), {required, code: 'invalid_value'});
    assert.deepEqual(probe('to_number(a)', data, required - 1).expected, {code: 'limit_exceeded'});
    assert.deepEqual(probe('to_number(a)', data, required).expected, {code: 'invalid_value'});
  }
  const data = {a: '1e309', b: 0};
  assert.deepEqual(model('type(to_number(a))', data), {required: 8, code: 'invalid_value'});
  assert.deepEqual(model('not_null(b,to_number(a))', data), {required: 9, code: 'invalid_value'});
  assert.deepEqual(model('type(to_number(a),b)', data), {required: 8, code: 'invalid_value'});
  assert.deepEqual(model('reverse(a,to_number(b))', {a: [], b: '1e309'}),
    {required: 9, code: 'invalid_value'});
  assert.deepEqual(model('to_number(a,reverse(b))', {a: 1, b: 0}),
    {required: 4, code: 'invalid_type'});
  assert.deepEqual(model('b || to_number(a)', {a: '1e309', b: 0}), {required: 2, result: 0});
});

test('reverse and to_number compose their distinct work rules through functions and pipes', () => {
  assert.deepEqual(model('to_number(reverse(a))', {a: '12', b: null}), {required: 7, result: 21});
  assert.deepEqual(model('to_number(reverse(a))', {a: '😀1', b: null}), {required: 8, result: null});
  assert.deepEqual(model('reverse(to_number(a))', {a: '12', b: null}), {required: 5, code: 'invalid_type'});
  assert.deepEqual(model('length(reverse(a))', {a: '😀e\u0301\0', b: null}), {required: 12, result: 4});
  assert.deepEqual(model('a | to_number(@)', {a: '-0', b: null}), {required: 6, result: 0});
  assert.deepEqual(model('to_number(a) | type(@)', {a: 'invalid', b: null}), {required: 6, result: 'null'});
  assert.deepEqual(model('length(reverse(a)) == to_number(b)', {a: '😀', b: '1'}),
    {required: 11, result: true});
});

test('array reverse materialization is bounded independently and only on executed paths', () => {
  const nested = (count, operand) => 'reverse('.repeat(count) + operand + ')'.repeat(count);
  const wide = Array(5000).fill(null);
  const data = {a: wide, b: null};
  // Twenty copies use the exact default result allowance without extra work
  // visits for the array elements; the next copy exceeds this model domain.
  assert.deepEqual(model(nested(20, 'a'), data), {required: 21, result: wide});
  assert.throws(() => model(nested(21, 'a'), data), /100000|max_results|copied|copies/i);
  assert.deepEqual(model('a || ' + nested(21, 'b'), {a: 0, b: wide}), {required: 2, result: 0});
  assert.throws(() => model('not_null(a,' + nested(21, 'b') + ')', {a: 0, b: wide}),
    /100000|max_results|copied|copies/i);
  // A rejected interpretation cannot consume the next interpretation's budget.
  assert.deepEqual(model(nested(20, 'a'), data), {required: 21, result: wide});
});


function assertJoinBoundary(expression, data, required, expected) {
  assert.deepEqual(model(expression, data), {required, ...expected}, expression);
  assert.deepEqual(probe(expression, data, required - 1).expected,
    {code: 'limit_exceeded'}, expression + ' one step below');
  assert.deepEqual(probe(expression, data, required).expected, expected, expression + ' exact budget');
  assert.deepEqual(probe(expression, data, required + 1).expected, expected, expression + ' one step above');
}

test('join charges one visit per element rather than per separator or text unit', () => {
  // The call and its two fields cost three; each array element adds one.
  assertJoinBoundary('join(a,b)', {a: '😀', b: []}, 3, {result: ''});
  assertJoinBoundary('join(a,b)', {a: 'unused'.repeat(1000), b: ['月😀']},
    4, {result: '月😀'});
  assertJoinBoundary('join(a,b)', {a: '/', b: ['月😀', 'e\u0301', '\0']},
    6, {result: '月😀/e\u0301/\0'});
});

test('joined strings compose with scalar length and UTF-16 reverse copy work', () => {
  const data = {a: '😀', b: ['月', 'e\u0301']};
  // join costs five. Its result has four scalars but five UTF-16 units.
  assertJoinBoundary('length(join(a,b))', data, 10, {result: 4});
  assertJoinBoundary('reverse(join(a,b))', data, 11, {result: '\u0301e😀月'});
});

test('join charges the first invalid element but neither its separator nor later elements', () => {
  const separator = '😀'.repeat(32768);
  assertJoinBoundary('join(a,b)', {a: separator, b: ['x', 0, 'late']},
    5, {code: 'invalid_type'});
  assertJoinBoundary('join(a,b)', {a: separator, b: [null, 'late']},
    4, {code: 'invalid_type'});
  // A correctly typed second argument is not traversed when the separator is invalid.
  assert.deepEqual(model('join(a,b)', {a: 0, b: ['x', null]}),
    {required: 3, code: 'invalid_type'});
});

test('join evaluates arguments before outer type or arity checks and before item visits', () => {
  // The first failed argument prevents evaluating the Unicode length on the right.
  assertJoinBoundary('join(length(a),length(b))', {a: 0, b: '😀'},
    3, {code: 'invalid_type'});
  // An invalid separator does not suppress the successful later argument's work.
  assertJoinBoundary('join(a,length(b))', {a: 0, b: '😀'},
    5, {code: 'invalid_type'});
  // length(b) costs two, then arity fails before the bad second item is visited.
  assertJoinBoundary('join(a,b,length(b))', {a: ',', b: ['x', null]},
    5, {code: 'invalid_arity'});
  assert.deepEqual(model('join(a,b,length(a))', {a: 0, b: []}),
    {required: 5, code: 'invalid_type'});
});

test('join reads frozen input aliases without modifying the items or separator', () => {
  const items = Object.freeze(['月', '', '😀', 'e\u0301']);
  const data = Object.freeze({a: '|', b: items});
  const before = JSON.stringify(data);
  assert.equal(model('join(a,b)', data).result, '月||😀|e\u0301');
  assert.equal(model('join(a,reverse(b))', data).result, 'e\u0301|😀||月');
  assert.equal(model('join(a,b)', data).result, '月||😀|e\u0301');
  assert.equal(JSON.stringify(data), before);
  assert.deepEqual(items, ['月', '', '😀', 'e\u0301']);
});

test('join output-domain limits count consumed UTF-16 prefixes including those before a bad item', () => {
  const largeSeparator = '😀'.repeat(32768);
  assert.equal(model('join(a,b)', {a: largeSeparator, b: []}).result, '');
  assert.equal(model('join(a,b)', {a: largeSeparator, b: ['x']}).result, 'x');
  assert.equal(model('join(a,b)', {a: largeSeparator, b: ['', '']}).result,
    largeSeparator);
  // Exactly 65536 output units fit; one more unit is outside this oracle's domain.
  assert.equal(model('join(a,b)', {a: '😀', b: ['x'.repeat(65534), '']}).result.length,
    65536);
  const outside = /join.*(bound|65536|output)|output.*(bound|65536)|prefix/i;
  assert.throws(() => model('join(a,b)', {a: '😀', b: ['x'.repeat(65535), '']}), outside);
  assert.deepEqual(model('join(a,b)', {a: 'x', b: ['y'.repeat(65535), '', null]}),
    {required: 6, code: 'invalid_type'});
  assert.throws(() => model('join(a,b)', {a: 'x', b: ['y'.repeat(65536), '', null]}),
    outside);
  // A rejected interpretation must leave no domain or work state in the next one.
  assert.deepEqual(model('join(a,b)', {a: '', b: ['ok']}), {required: 4, result: 'ok'});
});

test('join output-domain checks apply only after argument and branch selection', () => {
  const data = {a: '😀'.repeat(32768), b: ['x', 'y']};
  assert.deepEqual(model('a || join(a,b)', data), {required: 2, result: data.a});
  assert.deepEqual(model('b && join(a,b)', {a: data.a, b: []}),
    {required: 2, result: []});
  const outside = /join.*(bound|65536|output)|output.*(bound|65536)|prefix/i;
  assert.throws(() => model('a && join(a,b)', data), outside);
  assert.throws(() => model('not_null(a,join(a,b))', data), outside);
  // Outer arity is checked before a hypothetical overlong join starts its loop.
  assert.deepEqual(model('join(a,b,a)', data), {required: 4, code: 'invalid_arity'});
  // Argument errors likewise precede output-domain checking.
  assert.deepEqual(model('join(a,b,length(@),length(a,b))', data),
    {required: 8, code: 'invalid_arity'});
});


function assertAffixBoundary(expression, data, required, expected) {
  assert.deepEqual(model(expression, data), {required, ...expected}, expression);
  if (required > 1) {
    assert.deepEqual(probe(expression, data, required - 1).expected,
      {code: 'limit_exceeded'}, expression + ' one step below');
  }
  assert.deepEqual(probe(expression, data, required).expected, expected, expression + ' exact budget');
  assert.deepEqual(probe(expression, data, required + 1).expected, expected, expression + ' one step above');
}

test('prefix and suffix predicates return literal booleans with only three AST visits', () => {
  for (const [expression, a, b, result] of [
    ['starts_with(a,b)', 'abc', 'ab', true],
    ['starts_with(a,b)', 'abc', 'bc', false],
    ['ends_with(a,b)', 'abc', 'bc', true],
    ['ends_with(a,b)', 'abc', 'ab', false],
    ['starts_with(a,b)', 'abc', '', true],
    ['ends_with(a,b)', 'abc', '', true],
    ['starts_with(a,b)', '', '', true],
    ['ends_with(a,b)', '', '', true],
    ['starts_with(a,b)', '', 'x', false],
    ['ends_with(a,b)', '', 'x', false],
    ['starts_with(a,b)', 'a', 'ab', false],
    ['ends_with(a,b)', 'a', 'ab', false],
  ]) assertAffixBoundary(expression, {a, b}, 3, {result});
});

test('prefix and suffix predicates preserve Unicode code points without normalization or grapheme expansion', () => {
  for (const [expression, a, b, result] of [
    ['starts_with(a,b)', '月😀e\u0301', '月😀', true],
    ['ends_with(a,b)', '月😀e\u0301', '\u0301', true],
    ['starts_with(a,b)', 'é', 'e\u0301', false],
    ['ends_with(a,b)', 'e\u0301', 'é', false],
    ['starts_with(a,b)', '👨‍👩‍👧‍👦', '👨‍', true],
    ['ends_with(a,b)', '👨‍👩‍👧‍👦', '‍👦', true],
    ['starts_with(a,b)', '\0x\0', '\0', true],
    ['ends_with(a,b)', '\0x\0', '\0', true],
    ['starts_with(a,b)', 'Abc', 'a', false],
    ['ends_with(a,b)', 'a\nb', '\nb', true],
  ]) assertAffixBoundary(expression, {a, b}, 3, {result});
});

test('prefix and suffix matches charge no extra work for 65536 UTF-16 input units', () => {
  const entire = '😀'.repeat(32768);
  const lateMismatch = '😀'.repeat(32767) + '😁';
  for (const [expression, b, result] of [
    ['starts_with(a,b)', entire, true],
    ['starts_with(a,b)', lateMismatch, false],
    ['ends_with(a,b)', entire, true],
    ['ends_with(a,b)', lateMismatch, false],
    ['starts_with(a,b)', '', true],
    ['ends_with(a,b)', '', true],
  ]) assertAffixBoundary(expression, {a: entire, b}, 3, {result});
});

test('prefix and suffix arity checks precede argument types after the argument nodes are visited', () => {
  for (const name of ['starts_with', 'ends_with']) {
    for (const [a, b] of [[null, ''], [[], ''], ['', 0], ['', {x: '月'}]]) {
      assertAffixBoundary(name + '(a,b)', {a, b}, 3, {code: 'invalid_type'});
    }
    assertAffixBoundary(name + '()', {a: 0, b: null}, 1, {code: 'invalid_arity'});
    assertAffixBoundary(name + '(a)', {a: 0, b: null}, 2, {code: 'invalid_arity'});
    assertAffixBoundary(name + '(a,b,a)', {a: 0, b: null}, 4, {code: 'invalid_arity'});
  }
});

test('prefix and suffix calls preserve eager argument work and the first nested error', () => {
  // The failed length prevents all reverse work in the second argument.
  assertAffixBoundary('starts_with(length(a),reverse(b))', {a: 0, b: '月😀'},
    3, {code: 'invalid_type'});
  // Reverse copies three UTF-16 units before the outer invalid type is checked.
  assertAffixBoundary('ends_with(a,reverse(b))', {a: 0, b: '月😀'},
    7, {code: 'invalid_type'});
  // An argument error wins over the outer call's extra-argument error.
  assertAffixBoundary('starts_with(a,b,length(a))', {a: 0, b: 'x'},
    5, {code: 'invalid_type'});
  // A successful third argument is fully charged, then outer arity wins over type.
  assertAffixBoundary('ends_with(a,b,length(b))', {a: 0, b: '😀'},
    6, {code: 'invalid_arity'});
  assertAffixBoundary('not_null(a,starts_with(b,a))', {a: 0, b: 'x'},
    5, {code: 'invalid_type'});
});

test('prefix and suffix predicates compose with pipe rebinding and raw logical operands', () => {
  assertAffixBoundary('a | starts_with(a,b)', {a: {a: '月😀', b: '月'}, b: 'outer'},
    5, {result: true});
  assertAffixBoundary('a | ends_with(@,@)', {a: '😀', b: null},
    5, {result: true});
  assertAffixBoundary('starts_with(a,b) | ends_with(type(@),type(@))', {a: 'abc', b: 'ab'},
    9, {result: true});
  assertAffixBoundary('a || starts_with(a,b)', {a: 0, b: null},
    2, {result: 0});
  assertAffixBoundary('a && ends_with(a,b)', {a: false, b: 0},
    2, {result: false});
  assertAffixBoundary('starts_with(a,b) && length(a)', {a: '月😀', b: '月'},
    8, {result: 2});
  assertAffixBoundary('ends_with(a,b) || b', {a: 'abc', b: 'x'},
    5, {result: 'x'});
  assertAffixBoundary('starts_with(a,b) && ends_with(a,b)', {a: 'abc', b: 'bc'},
    4, {result: false});
  assertAffixBoundary('ends_with(a,b) || starts_with(a,b)', {a: 'abc', b: 'bc'},
    4, {result: true});
});

test('prefix and suffix failures leave subsequent budgets and frozen caller values intact', () => {
  const nested = Object.freeze({a: '月😀', b: '😀'});
  const data = Object.freeze({a: nested, b: 'outer'});
  const original = JSON.stringify(data);
  assert.deepEqual(probe('a | ends_with(a,b)', data, 4).expected,
    {code: 'limit_exceeded'});
  assertAffixBoundary('starts_with(a,b)', data, 3, {code: 'invalid_type'});
  assertAffixBoundary('a | ends_with(a,b)', data, 5, {result: true});
  assertAffixBoundary('a | starts_with(a,b)', data, 5, {result: false});
  assertAffixBoundary('a | ends_with(a,b)', data, 5, {result: true});
  assert.equal(JSON.stringify(data), original);
  assert.equal(data.a, nested);
});

test('prefix and suffix syntax is parsed completely even when a branch would be skipped', () => {
  const data = {a: 0, b: '😀'};
  for (const expression of [
    'a || starts_with(a,c)', 'a || ends_with(a,b[0])',
    'a || starts_with(a,unsupported(b))',
    'a || starts_with(a,b,)', 'a || ends_with(a b)',
    'a || starts_with(a,b))', 'a || starts_withx(a,b)',
    'a || ends_with(a,b).x',
  ]) assert.throws(() => model(expression, data), expression);
  // These calls are syntactically valid and never entered.
  assertAffixBoundary('a || starts_with()', data, 2, {result: 0});
  assertAffixBoundary('a || ends_with(a,b,a)', data, 2, {result: 0});
  // Input validation still applies before short-circuit evaluation.
  assert.throws(() => model('a || ends_with(a,b)', {a: 0, b: '\ud800'}),
    /well-formed UTF-16/);
});
