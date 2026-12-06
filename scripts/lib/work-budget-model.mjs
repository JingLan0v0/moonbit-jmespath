import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';

export const seed = 0x20261206;
export function canonical(value) {
  if (Array.isArray(value)) return '[' + value.map(canonical).join(',') + ']';
  if (value !== null && typeof value === 'object') {
    return '{' + Object.keys(value).sort().map(k => JSON.stringify(k) + ':' + canonical(value[k])).join(',') + '}';
  }
  return JSON.stringify(value);
}
function kind(value) {
  return value === null ? 'null' : Array.isArray(value) ? 'array' : typeof value;
}
// Count a recursively specified visit trace. Semantic equality is independently
// determined by canonical JSON, rather than the library's cursor implementation.
export function equalityWork(left, right) {
  let work = 1;
  if (kind(left) !== kind(right)) return work;
  if (typeof left === 'string') return work + Math.max(left.length, right.length);
  if (Array.isArray(left)) {
    if (left.length !== right.length) return work;
    for (let i = 0; i < left.length; i++) {
      work += equalityWork(left[i], right[i]);
      if (canonical(left[i]) !== canonical(right[i])) break;
    }
  } else if (left !== null && typeof left === 'object') {
    const keys = Object.keys(left);
    if (keys.length !== Object.keys(right).length) return work;
    for (const key of keys) {
      work += key.length;
      if (!Object.hasOwn(right, key)) break;
      work += equalityWork(left[key], right[key]);
      if (canonical(left[key]) !== canonical(right[key])) break;
    }
  }
  return work;
}
function validateData(data) {
  const pending = [[data.a, 0], [data.b, 0]];
  let nodes = 0;
  while (pending.length) {
    const [value, depth] = pending.pop();
    assert.ok(++nodes <= 8192 && depth <= 128, 'Replay value exceeds model depth/node bounds');
    const type = typeof value;
    if (type === 'number') assert.ok(Number.isFinite(value), 'Model numbers must be finite');
    else if (type === 'string') assert.ok(value.length <= 65536, 'Model string exceeds bound');
    else if (value === null || type === 'boolean') continue;
    else if (Array.isArray(value)) {
      assert.ok(value.length <= 8192 - nodes - pending.length, 'Replay value exceeds model depth/node bounds');
      for (const child of value) pending.push([child, depth + 1]);
    } else {
      assert.ok(type === 'object' && [null, Object.prototype].includes(Object.getPrototypeOf(value)), 'Expected a JSON model value');
      const keys = Object.keys(value);
      assert.ok(keys.length <= 8192 - nodes - pending.length, 'Replay value exceeds model depth/node bounds');
      for (const key of keys) {
        assert.ok(key.length <= 65536, 'Model key exceeds bound');
        pending.push([value[key], depth + 1]);
      }
    }
  }
}
export function model(expression, data) {
  assert.ok(data && Object.hasOwn(data, 'a') && Object.hasOwn(data, 'b'));
  validateData(data);
  if (['a == b', 'b == a', 'a != b'].includes(expression)) {
    const [left, right] = expression === 'b == a' ? [data.b, data.a] : [data.a, data.b];
    const equal = canonical(left) === canonical(right);
    return {required: 3 + equalityWork(left, right), result: expression === 'a != b' ? !equal : equal};
  }
  assert.equal(expression, 'contains(a,b)');
  if (Array.isArray(data.a)) {
    let required = 3;
    const result = data.a.some(candidate => {
      required += 1 + equalityWork(candidate, data.b);
      return canonical(candidate) === canonical(data.b);
    });
    return {required, result};
  }
  if (typeof data.a === 'string' && typeof data.b === 'string') {
    return {required: 3, result: data.a.includes(data.b)};
  }
  return {required: 3, code: 'invalid_type'};
}
export function probe(expression, data, budget, label = '') {
  assert.ok(Number.isSafeInteger(budget) && budget >= 1 && budget <= 1000000);
  const expected = model(expression, data);
  return {expression, data, budget, label, required: expected.required,
    expected: budget < expected.required ? {code: 'limit_exceeded'} :
      expected.code ? {code: expected.code} : {result: expected.result}};
}
export function buildCases() {
  let state = seed;
  const next = n => { state = (Math.imul(state, 1664525) + 1013904223) >>> 0; return state % n; };
  const leaves = [null, false, true, -0, 1, -1, 1.25, '', 'é', 'e\u0301', '月😀', '\0', 'quote"\\'];
  const keys = ['', 'x', '月😀', '__proto__', 'constructor', '0', '10', '2', 'a\0b'];
  const clone = x => JSON.parse(JSON.stringify(x));
  function value(depth) {
    if (!depth || next(3) === 0) return leaves[next(leaves.length)];
    if (next(2)) return Array.from({length: next(4)}, () => value(depth - 1));
    return Object.fromEntries(Array.from({length: next(4)}, () => [keys[next(keys.length)], value(depth - 1)]));
  }
  function reorder(x) {
    if (Array.isArray(x)) return x.map(reorder);
    if (x !== null && typeof x === 'object') return Object.fromEntries(Object.keys(x).reverse().map(k => [k, reorder(x[k])]));
    return x;
  }
  const scenarios = [];
  function add(expression, a, b, label, normative = false) {
    // Model the actual serialized member order, including integer-index keys.
    const data = clone({a, b});
    scenarios.push({expression, data, label, normative});
  }
  for (let i = 0; i < 256; i++) {
    const a = value(4);
    const b = i % 3 === 0 ? clone(a) : i % 3 === 1 ? reorder(a) : value(4);
    for (const expression of ['a == b', 'b == a', 'a != b']) add(expression, a, b, 'generated-' + i);
    const subjects = [[], [a, b], [value(3), value(3)], [b, a, b]];
    add('contains(a,b)', subjects[i % subjects.length], b, 'generated-membership-' + i);
  }
  const fixed = [
    ['a == b', {}, {}, 4, true],
    ['a == b', [1, 2], [1, 2], 6, true],
    ['a == b', [1, 2], [0, 2], 5, false],
    ['a == b', [1], [1, 2], 4, false],
    ['a == b', {'月😀': 0}, {x: 0}, 7, false],
    ['b == a', {'月😀': 0}, {x: 0}, 5, false],
    ['a == b', {'': 0}, {x: 0}, 4, false],
    ['a == b', Object.fromEntries([['__proto__', null]]), Object.fromEntries([['__proto__', null]]), 14, true],
    ['a == b', Object.fromEntries([['10', 1], ['2', 0]]), Object.fromEntries([['10', 1], ['2', 1]]), 6, false],
    ['a != b', [null], [false], 5, true],
    ['contains(a,b)', [[1, 2], [3, 4]], [3, 4], 10, true],
    ['contains(a,b)', [[1, 2], [3, 4]], [1, 2], 7, true],
    ['contains(a,b)', [], null, 3, false],
    ['contains(a,b)', '月😀text', '😀', 3, true],
    ['contains(a,b)', '', '', 3, true],
    ['contains(a,b)', {x: 1}, 1, 3, 'invalid_type'],
    ['contains(a,b)', 'text', 1, 3, 'invalid_type'],
    ['contains(a,b)', null, null, 3, 'invalid_type'],
  ];
  let left = 0, right = 1;
  for (let i = 0; i < 64; i++) { left = [left]; right = [right]; }
  fixed.push(['a == b', [left, 2], [right, 2], 69, false]);
  for (const [expression, a, b, required, result] of fixed) {
    const wire = clone({a, b});
    const actual = model(expression, wire);
    assert.equal(actual.required, required, 'Normative work: ' + expression);
    assert.deepEqual(actual.code ? actual.code : actual.result, result, 'Normative result');
    add(expression, a, b, 'normative-' + scenarios.length, true);
  }
  const probes = [];
  for (const c of scenarios) {
    const required = model(c.expression, c.data).required;
    for (const budget of [required - 1, required, required + 1]) probes.push(probe(c.expression, c.data, budget, c.label));
  }
  const corpusHash = createHash('sha256').update(JSON.stringify(probes)).digest('hex');
  return {probes, scenarios: scenarios.length, generatedScenarios: 1024, normativeScenarios: fixed.length, seed, corpusHash};
}
