import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';

export const seed = 0x4e554d31;
const zero = value => value === 0 ? 0 : value;

// JavaScript supplies both strict JSON syntax and an independent binary64
// converter. No production normalization or work-budget model is imported.
function oracle(text) {
  const parsed = JSON.parse(text);
  assert.equal(typeof parsed, 'number', 'Valid samples must be JSON numbers');
  const value = Number(text);
  assert.ok(Object.is(zero(parsed), zero(value)), 'Host numeric oracles disagree');
  return Number.isFinite(value) ? {ok: true, result: zero(value)} : {ok: false, code: 'invalid_value'};
}

export function buildNumericCases() {
  const families = [];
  const add = (id, coefficient, exponent, negative = false, golden) =>
    families.push({id, coefficient: String(coefficient), exponent, negative, golden});
  add('zero', 0, 0, false, 0); add('negative-zero', 0, 0, true, 0);
  add('one', 1, 0, false, 1); add('negative-one', 1, 0, true, -1);
  add('tenth', 1, -1, false, 0.1); add('negative-tenth', 1, -1, true, -0.1);
  add('safe-integer', 9007199254740991n, 0, false, Number.MAX_SAFE_INTEGER);
  add('rounded-integer', 9007199254740993n, 0, false, 9007199254740992);
  add('negative-rounded-integer', 9007199254740993n, 0, true, -9007199254740992);
  add('decimal-rounds-to-one', 10000000000000001n, -16, false, 1);
  add('overflow', 1, 309, false, Infinity); add('negative-overflow', 1, 309, true, -Infinity);
  add('underflow', 1, -400, false, 0); add('negative-underflow', 1, -400, true, 0);
  add('tiny', 1, -324, false, 0); add('negative-tiny', 1, -324, true, 0);
  add('rounded-min-subnormal', 5, -324, false, Number.MIN_VALUE);
  add('negative-rounded-min-subnormal', 5, -324, true, -Number.MIN_VALUE);
  add('max-finite', ((1n << 53n) - 1n) << 971n, 0, false, Number.MAX_VALUE);
  add('exact-min-subnormal', 5n ** 1074n, -1074, false, Number.MIN_VALUE);
  add('exact-min-normal', 5n ** 1022n, -1022, false, 2 ** -1022);
  add('translated-overflow', 1, 590132, false, Infinity);

  function triplet(id, coefficient, exponent, expected, negative = false) {
    for (const [index, delta] of [-1n, 0n, 1n].entries()) {
      const value = negative ? -expected[index] : expected[index];
      add(id + '-' + index, coefficient + delta, exponent, negative, value);
    }
  }
  // Exact decimal forms of binary midpoints: n/2^k = n*5^k/10^k.
  const halfOne = ((1n << 53n) + 1n) * 5n ** 53n;
  triplet('half-one', halfOne, -53, [1, 1, 1 + Number.EPSILON]);
  triplet('negative-half-one', halfOne, -53, [1, 1, 1 + Number.EPSILON], true);
  const halfSubnormal = 5n ** 1075n;
  triplet('half-subnormal', halfSubnormal, -1075, [0, 0, Number.MIN_VALUE]);
  triplet('negative-half-subnormal', halfSubnormal, -1075, [0, 0, Number.MIN_VALUE], true);
  const normalMidpoint = ((1n << 53n) - 1n) * 5n ** 1075n;
  triplet('half-normal', normalMidpoint, -1075,
    [2 ** -1022 - Number.MIN_VALUE, 2 ** -1022, 2 ** -1022]);
  triplet('half-overflow', (1n << 1024n) - (1n << 970n), 0,
    [Number.MAX_VALUE, Infinity, Infinity]);
  let state = seed;
  const next = limit => { state = (Math.imul(state, 1664525) + 1013904223) >>> 0; return state % limit; };
  for (let i = 0; i < 24; i++) {
    const digits = String(1 + next(9)) + Array.from({length: 16}, () => next(10)).join('');
    add('seeded-' + i, digits, next(661) - 350, next(2) === 1);
  }
  assert.equal(families.length, 64);

  const valid = [];
  for (const [index, family] of families.entries()) {
    const {id, coefficient: digits, exponent, negative, golden} = family;
    const sign = negative ? '-' : '';
    let forms;
    if (id === 'zero') forms = ['0', ...[1023, 1024, 1025].map(n => '0.' + '0'.repeat(n - 2))];
    else if (id === 'negative-zero') forms = ['-0', '-0.' + '0'.repeat(1022), '-0.' + '0'.repeat(4096), '-0.' + '0'.repeat(16384) + 'e999999'];
    else if (id === 'one') forms = ['1', ...[1023, 1024, 1025].map(n => '1.' + '0'.repeat(n - 2))];
    else if (id === 'negative-one') forms = ['-1', '-0.' + '0'.repeat(65000) + '1e65001', '-0.' + '0'.repeat(100000) + '1e100001', '-10e-1'];
    else {
      forms = [sign + digits + 'e' + exponent,
        sign + digits + '0'.repeat(1024) + 'e' + (exponent - 1024),
        sign + '0.' + '0'.repeat(4096) + digits + 'e' + (exponent + 4096 + digits.length),
        sign + digits + '0'.repeat(16384) + 'e' + (exponent - 16384)];
      if (id === 'translated-overflow') forms[2] = '0.' + '0'.repeat(65227) + '1e655360';
      if (index % 3 === 0) forms[3] = ' \t' + forms[3] + '\r\n';
    }
    const expected = oracle(forms[0]);
    if (typeof golden === 'number') {
      assert.ok(Object.is(zero(Number(forms[0])), zero(golden)), 'Golden midpoint mismatch: ' + id);
    }
    for (const [variant, text] of forms.entries()) {
      assert.deepEqual(oracle(text), expected, 'Exact decimal transformation changed value: ' + id);
      valid.push({id: id + '-' + variant, family: id, text, expected});
    }
  }
  const malformed = ['', ' ', '+1', '01', '-01', '.1', '1.', '-', '+', '1e', '1e+', '1e-', '--1', '++1',
    '1 2', '1\n2', '0x10', '0b10', '0o10', '1_000', 'NaN', 'Infinity', '-Infinity', '1x', '1\0',
    '\u00a01', '1\u00a0', '1\ufeff', '١', '1e309x', '1e309😀', '[1,]'];
  for (let i = 0; i < 32; i++) {
    malformed.push(valid[(i * 7) % valid.length].text + ['x', ' e+', ' 0', '.', 'e+', '\0'][i % 6]);
  }
  const invalid = malformed.map((text, index) => {
    assert.throws(() => JSON.parse(text), 'Malformed sample must be invalid JSON, not merely a non-number');
    return {id: 'invalid-' + index, text, expected: {ok: true, result: null}};
  });
  assert.equal(valid.length, 256); assert.equal(invalid.length, 64);
  const cases = [...valid, ...invalid];
  assert.ok(cases.every(c => c.text.length <= 200000), 'Numeric text exceeds fixed size bound');
  const textBytes = cases.reduce((total, c) => total + Buffer.byteLength(c.text), 0);
  assert.ok(textBytes < 4 * 1024 * 1024, 'Numeric corpus exceeds fixed byte bound');
  const outcomes = {finite: 0, zero: 0, invalidValue: 0, convertedNull: 64, invalidJson: 64};
  for (const c of valid) outcomes[c.expected.ok ? c.expected.result === 0 ? 'zero' : 'finite' : 'invalidValue'] += 2;
  const corpusHash = createHash('sha256').update(JSON.stringify({seed, valid, invalid})).digest('hex');
  return {seed, families: families.length, valid, invalid, outcomes, corpusHash, textBytes,
    maxTextUnits: Math.max(...cases.map(c => c.text.length))};
}
