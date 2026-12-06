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
    else if (type === 'string') {
      assert.ok(value.length <= 65536, 'Model string exceeds bound');
      assert.ok(value.isWellFormed(), 'Model string must be well-formed UTF-16');
    }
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
        assert.ok(key.isWellFormed(), 'Model key must be well-formed UTF-16');
        pending.push([value[key], depth + 1]);
      }
    }
  }
}
// null denotes a variadic function accepting at least one argument.
const functionArity = {contains: 2, type: 1, length: 1, not_null: null, reverse: 1, to_number: 1, join: 2, starts_with: 2, ends_with: 2};

// This deliberately small grammar is parsed with precedence layers, independently
// of the production Pratt parser. Validate skipped branches too, so replay cannot
// smuggle unsupported expressions past a successful short circuit.
function parseModelExpression(expression) {
  assert.ok(typeof expression === 'string' && expression.length <= 512, 'Model expression exceeds 512 characters');
  const tokens = expression.match(/contains|not_null|length|type|reverse|to_number|join|starts_with|ends_with|[ab@]|&&|\|\||==|!=|[!|(),]|[ \t\r\n]+/g) || [];
  assert.equal(tokens.join(''), expression, 'Unsupported model expression');
  const input = tokens.filter(t => !/^[ \t\r\n]+$/.test(t));
  assert.ok(input.length > 0 && input.length <= 128, 'Model expression exceeds token bounds');
  let pos = 0, nodes = 0, depth = 0;
  function node(op, ...children) {
    assert.ok(++nodes <= 96, 'Model expression exceeds node bounds');
    return {op, children};
  }
  function take(token) {
    if (input[pos] !== token) return false;
    pos++;
    return true;
  }
  function expect(token) { assert.ok(take(token), 'Expected model token ' + token); }
  const levels = [['|'], ['||'], ['&&'], ['==', '!=']];
  function layer(index) {
    if (index === levels.length) return primary();
    let left = layer(index + 1);
    while (levels[index].includes(input[pos])) {
      const op = input[pos++];
      left = node(op, left, layer(index + 1));
    }
    return left;
  }
  function nested(action) {
    assert.ok(++depth <= 64, 'Model expression exceeds depth bounds');
    try { return action(); } finally { depth--; }
  }
  function primary() {
    return nested(() => {
      if (take('!')) return node('!', primary());
      if (take('(')) { const inner = layer(0); expect(')'); return inner; }
      if (Object.hasOwn(functionArity, input[pos])) {
        const name = input[pos++];
        expect('(');
        const args = [];
        if (!take(')')) {
          do { args.push(layer(0)); } while (take(','));
          expect(')');
        }
        return node(name, ...args);
      }
      const token = input[pos++];
      assert.ok(['a', 'b', '@'].includes(token), 'Unsupported model operand');
      return node(token);
    });
  }
  const tree = layer(0);
  assert.equal(pos, input.length, 'Trailing model tokens');
  return tree;
}
function truthy(value) {
  if (value === null || value === false || value === '') return false;
  if (Array.isArray(value)) return value.length > 0;
  if (typeof value === 'object') return Object.keys(value).length > 0;
  return true; // In particular, zero is true in JMESPath.
}
function interpret(expression, data, coverage) {
  assert.ok(data && typeof data === 'object' && !Array.isArray(data) &&
    [null, Object.prototype].includes(Object.getPrototypeOf(data)), 'Expected model data object');
  assert.deepEqual(Object.keys(data).sort(), ['a', 'b'], 'Model data must contain exactly a and b');
  validateData(data);
  // The harness sees JSON transport, which normalizes negative zero and key order.
  data = JSON.parse(JSON.stringify(data));
  const tree = parseModelExpression(expression);
  const count = (name, amount = 1) => { if (coverage) coverage[name] += amount; };
  let arrayElementsCopied = 0;
  function visit(tree, context) {
    const {op, children} = tree;
    if (op === '@') return {required: 1, result: context};
    if (op === 'a' || op === 'b') return {required: 1, result:
      context !== null && typeof context === 'object' && !Array.isArray(context) &&
      Object.hasOwn(context, op) ? context[op] : null};
    if (Object.hasOwn(functionArity, op)) {
      let required = 1;
      if (op === 'not_null') count('notNullCalls');
      if (op === 'type') count('typeCalls');
      if (op === 'join') count('joinCalls');
      if (op === 'starts_with') count('startsWithCalls');
      if (op === 'ends_with') count('endsWithCalls');
      const values = [];
      // Functions evaluate all arguments from left to right before validating
      // arity/types or choosing a not_null result.
      for (const child of children) {
        const value = visit(child, context);
        required += value.required;
        if (value.code) {
          count('eagerArgumentErrors');
          return {required, code: value.code};
        }
        values.push(value.result);
      }
      const expected = functionArity[op];
      if (expected === null ? values.length < 1 : values.length !== expected) {
        count('arityErrors');
        return {required, code: 'invalid_arity'};
      }
      const subject = values[0];
      if (op === 'type') return {required, result: kind(subject)};
      if (op === 'not_null') {
        for (const value of values) {
          if (value !== null) {
            count('notNullFound');
            return {required, result: value};
          }
        }
        count('notNullAllNull');
        return {required, result: null};
      }
      if (op === 'starts_with' || op === 'ends_with') {
        const trace = op === 'starts_with' ? 'startsWith' : 'endsWith';
        if (typeof subject !== 'string' || typeof values[1] !== 'string') {
          count(trace + 'Invalid');
          return {required, code: 'invalid_type'};
        }
        // The model uses the host's string predicate, without character fees.
        // Well-formed UTF-16 is already part of the shared input domain.
        const result = op === 'starts_with' ? subject.startsWith(values[1]) : subject.endsWith(values[1]);
        count(trace + (result ? 'Matched' : 'NotMatched'));
        return {required, result};
      }
      if (op === 'join') {
        const items = values[1];
        if (typeof subject !== 'string' || !Array.isArray(items)) {
          count('joinArgumentInvalid');
          return {required, code: 'invalid_type'};
        }
        // Find the stopping point independently of the production iterator.
        // Only strings before a bad element contribute output; the bad element
        // itself is visited before its type error, without adding a separator.
        const invalid = items.findIndex(value => typeof value !== 'string');
        const prefixLength = invalid < 0 ? items.length : invalid;
        const prefixUnits = items.slice(0, prefixLength).reduce((sum, text) => sum + text.length, 0) +
          Math.max(0, prefixLength - 1) * subject.length;
        assert.ok(prefixUnits <= 65536,
          'Join valid prefix exceeds model output domain 65536 UTF-16 units');
        const visited = invalid < 0 ? items.length : invalid + 1;
        required += visited; count('joinElementsVisited', visited);
        if (invalid >= 0) {
          count('joinElementInvalid');
          return {required, code: 'invalid_type'};
        }
        count('joinStringResult'); count('joinOutputUnits', prefixUnits);
        return {required, result: items.join(subject)};
      }
      if (op === 'length') {
        if (typeof subject === 'string') {
          count('lengthString');
          let result = 0;
          for (const _ of subject) result++;
          return {required: required + result, result};
        }
        if (Array.isArray(subject)) {
          count('lengthArray');
          return {required, result: subject.length};
        }
        if (subject !== null && typeof subject === 'object') {
          count('lengthObject');
          return {required, result: Object.keys(subject).length};
        }
        count('lengthInvalid');
        return {required, code: 'invalid_type'};
      }
      if (op === 'reverse') {
        if (typeof subject === 'string') {
          count('reverseString');
          return {required: required + subject.length, result: [...subject].reverse().join('')};
        }
        if (Array.isArray(subject)) {
          arrayElementsCopied += subject.length;
          assert.ok(arrayElementsCopied <= 100000,
            'Model array copies exceed default max_results 100000');
          count('reverseArray'); count('arrayElementsCopied', subject.length);
          return {required, result: [...subject].reverse()};
        }
        count('reverseInvalid');
        return {required, code: 'invalid_type'};
      }
      if (op === 'to_number') {
        if (typeof subject === 'number') {
          count('numberIdentity');
          return {required, result: subject};
        }
        if (typeof subject !== 'string') {
          count('numberRejectedType');
          return {required, result: null};
        }
        let scanned = 0;
        for (const scalar of subject) {
          scanned++;
          if (!/^[0-9 \t\r\n+eE.-]$/.test(scalar)) {
            count('numberEarlyRejected'); count('numberScanScalars', scanned);
            return {required: required + scanned, result: null};
          }
        }
        count('numberScanScalars', scanned);
        required += scanned;
        // The whitelist alone permits +1, 01, or isolated signs. Check the
        // complete JSON-number grammar before delegating binary64 conversion
        // to the host, independently of the MoonBit JSON parser.
        const numeric = /^[ \t\r\n]*-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?[ \t\r\n]*$/;
        if (!numeric.test(subject)) {
          count('numberStringInvalid');
          return {required, result: null};
        }
        const result = Number(subject);
        if (!Number.isFinite(result)) {
          count('numberOverflow');
          return {required, code: 'invalid_value'};
        }
        count('numberStringValid');
        return {required, result};
      }
      assert.equal(op, 'contains');
      if (Array.isArray(subject)) {
        const result = subject.some(candidate => {
          required += 1 + equalityWork(candidate, values[1]);
          return canonical(candidate) === canonical(values[1]);
        });
        return {required, result};
      }
      if (typeof subject === 'string' && typeof values[1] === 'string') {
        return {required, result: subject.includes(values[1])};
      }
      return {required, code: 'invalid_type'};
    }
    const left = visit(children[0], context);
    let required = 1 + left.required;
    if (left.code) return {required, code: left.code};
    if (op === '!') { count('negations'); return {required, result: !truthy(left.result)}; }
    if (op === '&&' || op === '||') {
      const takeRight = op === '&&' ? truthy(left.result) : !truthy(left.result);
      count((op === '&&' ? 'and' : 'or') + (takeRight ? 'Taken' : 'Skipped'));
      if (!takeRight) return {required, result: left.result};
    }
    if (op === '|') count('pipes');
    const right = visit(children[1], op === '|' ? left.result : context);
    required += right.required;
    if (right.code) return {required, code: right.code};
    if (['&&', '||', '|'].includes(op)) return {required, result: right.result};
    assert.ok(op === '==' || op === '!=');
    required += equalityWork(left.result, right.result);
    const equal = canonical(left.result) === canonical(right.result);
    return {required, result: op === '!=' ? !equal : equal};
  }
  const result = visit(tree, data);
  if (coverage) {
    const category = result.code ?
      {invalid_arity: 'invalidArity', invalid_type: 'invalidType', invalid_value: 'invalidValue'}[result.code] :
      typeof result.result === 'boolean' ? 'booleanResults' : 'valueResults';
    assert.ok(category, 'Unsupported model error category');
    count(category);
  }
  // Keep conversion-produced -0 internally; the supported operations cannot
  // observe its sign. MoonJMES emits a scalar numeric zero as JSON 0.
  if (!result.code && Object.is(result.result, -0)) result.result = 0;
  return result;
}
export function model(expression, data) {
  return interpret(expression, data);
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
  // A separate set of compositional templates exercises executed and skipped
  // branches, original JSON values, and the current-node context after pipes.
  const compositions = [
    'a && b', 'a || b', '!a', '!!a',
    'a && contains(b,a)', 'a || contains(b,a)',
    'contains(a,b) && b', 'contains(a,b) || b',
    '(a == b) && (b || a)', '(a != b) || contains(a,b)',
    'a | b', 'a | @', 'a | (b || @)',
    '(a || b) | contains(@,@)', 'contains(a,b || a)', 'a || b && !a',
  ];
  for (let i = 0; i < 128; i++) {
    const a = i % 4 === 0 ? leaves[i % leaves.length] :
      i % 4 === 1 ? {a: value(2), b: value(2)} : value(4);
    const b = value(3);
    for (const expression of compositions) add(expression, a, b, 'generated-composition-' + i);
  }
  const functionCompositions = [
    'not_null(a,b)', 'not_null(a)', 'not_null(a,b,a)',
    'not_null(a,length(b))', 'not_null(length(a),length(b))',
    'not_null(a,b) | length(@)', 'not_null(a || b,b)',
    'not_null(a && b,type(a))', 'not_null(type(a),length(b))',
    'type(a)', 'type(b)', 'type(length(a))', 'length(type(a))',
    'length(a)', 'length(b)', 'length(not_null(a,b))',
    'a | length(@)', 'a | type(length(@))',
    'length(a) == length(b)', 'contains(a,type(b))',
    'a || length()', 'a && type(a,b)', 'not_null(a,length())',
    'length(a,length(b))',
  ];
  const functionInputs = [null, false, 0, '', [], {}, '月😀', 'e\u0301',
    [null, false], {x: []}, '\0', '👨‍👩‍👧‍👦'];
  for (let i = 0; i < 128; i++) {
    const a = i % 3 === 0 ? value(4) : functionInputs[i % functionInputs.length];
    const b = i % 5 === 0 ? value(3) : functionInputs[(i * 7 + 3) % functionInputs.length];
    for (const expression of functionCompositions) add(expression, a, b, 'generated-function-' + i);
  }
  const transformCompositions = [
    'reverse(a)', 'reverse(b)', 'reverse(reverse(a))', 'length(reverse(a))',
    'type(reverse(a))', 'not_null(reverse(a),reverse(a))', 'reverse(a) == a',
    'reverse(a) == reverse(b)', 'a | reverse(@)', 'a || reverse(b)',
    'a && reverse(b)', 'reverse(a,b)', 'to_number(a)', 'to_number(b)',
    'to_number(to_number(a))', 'type(to_number(a))', 'to_number(reverse(a))',
    'reverse(to_number(a))', 'not_null(a,to_number(b))', 'to_number(a) || b',
    'to_number(a) && b', 'to_number(a) | type(@)', 'a || to_number()',
    'to_number(a,reverse(b))',
  ];
  const transformInputs = [null, false, 0, 1.25, '', [], {}, [1, 2],
    '月😀', 'e\u0301', '\0', '-0', ' 1 ', '+1', '01', '1e309', '-1e-999',
    '1😀999', '0x10', '1e309x', '\u00a01', '👨‍👩‍👧‍👦', {a: '12', b: [1, 2]}];
  for (let i = 0; i < 128; i++) {
    const a = i % 4 === 0 ? value(4) : transformInputs[i % transformInputs.length];
    const b = i % 5 === 0 ? value(3) : transformInputs[(i * 7 + 3) % transformInputs.length];
    for (const expression of transformCompositions) add(expression, a, b, 'generated-transform-' + i);
  }
  const generatedScenarios = scenarios.length;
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
  fixed.push(
    ['a || b', 0, 9, 2, 0],
    ['a || b', -0, 9, 2, 0],
    ['a && b', 0, {x: 1}, 3, {x: 1}],
    ['a && b', [], 9, 2, []],
    ['a && b', {}, 9, 2, {}],
    ['a && b', null, 9, 2, null],
    ['a && b', false, 9, 2, false],
    ['a && b', '', 9, 2, ''],
    ['a || b', [], {x: 1}, 3, {x: 1}],
    ['!a', 0, 9, 2, false],
    ['!a', [], 9, 2, true],
    ['!!a', 0, 9, 3, true],
    ['a || contains(a,b)', 0, 1, 2, 0],
    ['a && contains(b,a)', {}, 1, 2, {}],
    ['a || contains(a,b)', {}, 1, 5, 'invalid_type'],
    ['a && contains(a,b)', 0, 1, 5, 'invalid_type'],
    ['!contains(a,b)', 0, 1, 4, 'invalid_type'],
    ['a | b', {b: 'inner'}, 'outer', 3, 'inner'],
    ['a | (a || b)', {a: null, b: 'inner'}, 'outer', 5, 'inner'],
    ['a | (b || @)', {b: 0}, 'outer', 4, 0],
    ['a | (b || @)', {b: false}, 'outer', 5, {b: false}],
    ['(a || b) | @', 0, 9, 4, 0],
    ['a | contains(@,b)', null, 1, 5, 'invalid_type'],
    ['contains(a,contains(a,b))', 0, 1, 5, 'invalid_type'],
    ['(a == b) && contains(a,b)', [], [], 8, false],
    ['(a != b) || contains(a,b)', 0, 1, 5, true],
    ['contains(a || b,b)', [], '', 5, true],
    ['contains(a,b) | (!@ || @)', [], null, 7, true],
    ['!a == b', [], false, 5, false],
    ['a || b | @', 0, 9, 4, 0],
    ['a || (b | @)', 0, 9, 2, 0],
  );
  fixed.push(
    ['not_null(a,b)', null, null, 3, null],
    ['not_null(a,b)', false, null, 3, false],
    ['not_null(a,b)', 0, 1, 3, 0],
    ['not_null(a,b)', '', 'fallback', 3, ''],
    ['not_null(a,b)', [], [1], 3, []],
    ['not_null(a,b)', {}, {x: 1}, 3, {}],
    ['not_null(a)', null, 0, 2, null],
    ['not_null(a,b,a)', null, '月😀', 4, '月😀'],
    ['not_null(a,length(b))', 0, null, 4, 'invalid_type'],
    ['not_null(a,length(b))', 0, '月😀', 6, 0],
    ['not_null(a,length(b))', 0, '😀'.repeat(64), 68, 0],
    ['not_null(a,type(b))', 0, null, 4, 0],
    ['not_null(length(a),length(b))', '月😀', 'e\u0301', 9, 2],
    ['not_null(length(a),length(a))', 0, '', 3, 'invalid_type'],
    ['type(a)', null, 0, 2, 'null'],
    ['type(a)', false, 0, 2, 'boolean'],
    ['type(a)', 0, 0, 2, 'number'],
    ['type(a)', '月😀', 0, 2, 'string'],
    ['type(a)', [], 0, 2, 'array'],
    ['type(a)', {}, 0, 2, 'object'],
    ['length(a)', '月😀', 0, 4, 2],
    ['length(a)', 'e\u0301', 0, 4, 2],
    ['length(a)', '\0', 0, 3, 1],
    ['length(a)', '', 0, 2, 0],
    ['length(a)', '👨‍👩‍👧‍👦', 0, 9, 7],
    ['length(a)', 'abc', 0, 5, 3],
    ['length(a)', ['😀', null], 0, 2, 2],
    ['length(a)', {}, 0, 2, 0],
    ['length(a)', Object.fromEntries([['__proto__', [1, 2]], ['月😀', {}]]), 0, 2, 2],
    ['length(a)', false, 0, 2, 'invalid_type'],
    ['length(a)', null, 0, 2, 'invalid_type'],
    ['length(a)', 0, 0, 2, 'invalid_type'],
    ['type(length(a))', '月😀', 0, 5, 'number'],
    ['length(type(a))', null, 0, 7, 4],
    ['length(type(a))', 0, 0, 9, 6],
    ['a | type(length(@))', '月😀', 0, 7, 'number'],
    ['not_null(a,b) | length(@)', '月😀', 'fallback', 8, 2],
    ['length(a) == length(b)', '月😀', 'e\u0301', 10, true],
    ['contains(a,type(b))', ['null', 'number'], 0, 20, true],
    ['not_null(a && b,type(a))', 0, false, 6, false],
    ['type(a,b)', 0, 0, 3, 'invalid_arity'],
    ['length(a,b)', 0, 0, 3, 'invalid_arity'],
    ['not_null(a,length())', 0, null, 3, 'invalid_arity'],
    ['length(a,length(b))', 0, null, 4, 'invalid_type'],
    ['length(a,length(b))', 0, [], 4, 'invalid_arity'],
    ['a || length()', 0, null, 2, 0],
    ['a || length()', {}, null, 3, 'invalid_arity'],
    ['a && not_null()', [], null, 2, []],
    ['a && not_null()', 0, null, 3, 'invalid_arity'],
    ['not_null(a,contains())', 0, null, 3, 'invalid_arity'],
    ['length(type(a,b))', 0, null, 4, 'invalid_arity'],
    ['contains(a,type())', 0, null, 3, 'invalid_arity'],
    ['type(not_null(a,b))', 0, null, 4, 'number'],
  );
  fixed.push(
    ['reverse(a)', '', null, 2, ''],
    ['reverse(a)', '月😀', null, 5, '😀月'],
    ['reverse(a)', 'e\u0301', null, 4, '\u0301e'],
    ['reverse(a)', '\0', null, 3, '\0'],
    ['reverse(a)', '👨‍👩‍👧‍👦', null, 13, '👦‍👧‍👩‍👨'],
    ['reverse(a)', [1, 2], null, 2, [2, 1]],
    ['reverse(a)', [{x: 1}, [2, 3]], null, 2, [[2, 3], {x: 1}]],
    ['reverse(a)', {}, null, 2, 'invalid_type'],
    ['reverse(a)', 0, null, 2, 'invalid_type'],
    ['not_null(reverse(a),reverse(a))', [1, 2], null, 5, [2, 1]],
    ['reverse(a) == a', [1, 2], null, 6, false],
    ['reverse(reverse(a))', [1, 2], null, 3, [1, 2]],
    ['reverse(a,b)', [], null, 3, 'invalid_arity'],
    ['a || reverse()', 0, null, 2, 0],
    ['a || reverse()', {}, null, 3, 'invalid_arity'],
    ['to_number(a)', '-0', null, 4, 0],
    ['to_number(a)', '-0.0', null, 6, 0],
    ['to_number(a)', '-0e-999', null, 9, 0],
    ['to_number(a)', ' 1 ', null, 5, 1],
    ['to_number(a)', '0.1', null, 5, 0.1],
    ['to_number(a)', 1.25, null, 2, 1.25],
    ['to_number(a)', [1], null, 2, null],
    ['to_number(a)', false, null, 2, null],
    ['to_number(a)', '', null, 2, null],
    ['to_number(a)', '01', null, 4, null],
    ['to_number(a)', '+1', null, 4, null],
    ['to_number(a)', '1e+', null, 5, null],
    ['to_number(a)', '0x10', null, 4, null],
    ['to_number(a)', '123x999', null, 6, null],
    ['to_number(a)', '1😀999', null, 4, null],
    ['to_number(a)', '\u00a01', null, 3, null],
    ['to_number(a)', '1e309x', null, 8, null],
    ['to_number(a)', '1e309', null, 7, 'invalid_value'],
    ['to_number(a)', '-1e309', null, 8, 'invalid_value'],
    ['to_number(a)', '1e-999', null, 8, 0],
    ['to_number(a)', '-1e-999', null, 9, 0],
    ['type(to_number(a))', '1e309', 0, 8, 'invalid_value'],
    ['not_null(b,to_number(a))', '1e309', 0, 9, 'invalid_value'],
    ['to_number(a,b)', '1', null, 3, 'invalid_arity'],
    ['reverse(a,to_number(b))', [], '1e309', 9, 'invalid_value'],
    ['to_number(reverse(a))', '12', null, 7, 21],
    ['to_number(reverse(a))', '😀1', null, 8, null],
    ['reverse(to_number(a))', '12', null, 5, 'invalid_type'],
    ['length(reverse(a))', '😀e\u0301\0', null, 12, 4],
    ['a | to_number(@)', '-0', null, 6, 0],
    ['to_number(a) | type(@)', 'invalid', null, 6, 'null'],
    ['length(reverse(a)) == to_number(b)', '😀', '1', 11, true],
    ['to_number(a) || b', '0', 'fallback', 4, 0],
    ['to_number(a) || b', 'junk', 7, 5, 7],
    ['not_null(a,to_number(b))', 0, '-0', 6, 0],
    // A long decimal with a large positive exponent must still overflow. This
    // remains inside the replay string domain and exposed a real parser defect.
    ['to_number(a)', '0.' + '0'.repeat(65227) + '1e655360', null, 65239, 'invalid_value'],
  );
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
  // Append after the original reference cases so every historical probe,
  // including its label and order, remains an unchanged prefix of the corpus.
  const joinCompositions = [
    'join(a,b)', 'join(a,reverse(b))', 'reverse(join(a,b))', 'length(join(a,b))',
    'type(join(a,b))', 'not_null(a,join(a,b))', 'join(join(a,b),b)', 'join(a,b) == a',
    'join(a,b) || a', 'a && join(a,b)', 'a || join(a,b)', 'to_number(join(a,b))',
    'join(a,b,a)', 'join(a,length(b))', 'a | join(a,b)', 'join(a,not_null(b,a))',
  ];
  const separators = ['', '-', '😀', '\0', '"\\\n', 0, null, {a: '-', b: ['x', 'y']}];
  const joinInputs = [[], ['x'], ['', ''], ['月', 'e\u0301', ''], ['"', '\\', '\n'],
    ['1', 'e', '3'], ['1', 'e', '309'], ['x', 0, 'later'], ['x', null], [false, 'later'], null, 'not-array'];
  for (let i = 0; i < 128; i++) {
    const a = i % 5 === 0 ? value(2) : separators[i % separators.length];
    const b = i % 7 === 0 ? value(2) : joinInputs[(i * 5 + 1) % joinInputs.length];
    for (const expression of joinCompositions) add(expression, a, b, 'generated-join-' + i);
  }
  const joinFixed = [
    ['join(a,b)', '-', [], 3, ''],
    ['join(a,b)', '-', ['x', 'y'], 5, 'x-y'],
    ['join(a,b)', '', ['a', '', 'b'], 6, 'ab'],
    ['join(a,b)', '-', ['', ''], 5, '-'],
    ['join(a,b)', '😀', ['月', 'e\u0301', ''], 6, '月😀e\u0301😀'],
    ['join(a,b)', '\0', ['"', '\\', '\n'], 6, '"\0\\\0\n'],
    ['join(a,reverse(b))', '-', ['x', 'y'], 6, 'y-x'],
    ['length(join(a,b))', '😀', ['月', 'x'], 9, 3],
    ['reverse(join(a,b))', '😀', ['月', 'x'], 10, 'x😀月'],
    ['join(join(a,b),b)', '-', ['x', 'y'], 9, 'xx-yy'],
    ['to_number(join(a,b))', '', ['1', 'e', '3'], 10, 1000],
    ['to_number(join(a,b))', '', ['1', 'e', '309'], 12, 'invalid_value'],
    ['a | join(a,b)', {a: '-', b: ['x', 'y']}, 0, 7, 'x-y'],
    ['a || join(a,b)', 0, null, 2, 0],
    ['a && join(a,b)', '', null, 2, ''],
    ['not_null(a,join(a,b))', '-', ['x', 'y'], 7, '-'],
    ['not_null(a,join(a,b))', '-', ['x', 0], 7, 'invalid_type'],
    ['join(a,b)', 0, ['x', 'y'], 3, 'invalid_type'],
    ['join(a,b)', '-', 'not-array', 3, 'invalid_type'],
    ['join(a,b)', '-', [false, 'later'], 4, 'invalid_type'],
    ['join(a,b)', '-', ['x', 0, 'later'], 5, 'invalid_type'],
    ['join(a,b,a)', '-', ['x', 0], 4, 'invalid_arity'],
    ['join(a,length(b))', '-', null, 4, 'invalid_type'],
    ['join(a,length())', '-', null, 3, 'invalid_arity'],
    ['join(a,to_number(b),b)', '-', '1e309', 9, 'invalid_value'],
    ['join(a,not_null(b,a))', '-', [], 5, ''],
    ['join(a,b)', 'x'.repeat(65536), [], 3, ''],
    ['join(a,b)', 'x'.repeat(65536), ['ok'], 4, 'ok'],
    ['join(a,b)', '', ['x'.repeat(65536)], 4, 'x'.repeat(65536)],
    ['join(a,b)', 'x'.repeat(65536), ['', ''], 5, 'x'.repeat(65536)],
    ['a || join()', {}, null, 3, 'invalid_arity'],
    ['a || join()', 0, null, 2, 0],
  ];
  for (const [expression, a, b, required, result] of joinFixed) {
    const actual = model(expression, clone({a, b}));
    assert.equal(actual.required, required, 'Normative join work: ' + expression);
    assert.deepEqual(actual.code ? actual.code : actual.result, result, 'Normative join result');
    add(expression, a, b, 'normative-' + scenarios.length, true);
  }
  // Preserve the complete pre-predicate corpus as a stable probe prefix.
  const predicateCompositions = [
    'starts_with(a,b)', 'ends_with(a,b)', '!starts_with(a,b)',
    'starts_with(a,b) && ends_with(a,b)', 'starts_with(a,b) || a',
    'not_null(a,ends_with(a,b))', 'starts_with(reverse(a),b)', 'ends_with(reverse(a),b)',
    'a | starts_with(a,b)', 'a | ends_with(a,b)', 'starts_with(a,to_number(b))',
    'ends_with(length(a),to_number(b))', 'starts_with(a,b,a)', 'a || ends_with()',
    'starts_with(join(a,b),a)', 'ends_with(join(a,b),a)',
  ];
  const predicateSubjects = ['', 'a', '月😀e\u0301', '👨‍👩‍👧‍👦', '\0"\\\n', 'abc', 0, null,
    {a: '月😀', b: '😀'}, ['x', 'y']];
  const predicateEdges = ['', 'a', '😀', 'e\u0301', '👨‍', '👧‍👦', '\0', '"\\\n',
    0, null, ['', 'y'], ['月', ''], '1e309', '1'];
  for (let i = 0; i < 128; i++) {
    const a = i % 5 === 0 ? value(2) : predicateSubjects[i % predicateSubjects.length];
    const b = i % 7 === 0 ? value(2) : predicateEdges[(i * 5 + 1) % predicateEdges.length];
    for (const expression of predicateCompositions) add(expression, a, b, 'generated-predicate-' + i);
  }
  const predicateFixed = [
    ['starts_with(a,b)', '', '', 3, true],
    ['ends_with(a,b)', '', '', 3, true],
    ['starts_with(a,b)', 'x', '', 3, true],
    ['ends_with(a,b)', 'x', '', 3, true],
    ['starts_with(a,b)', '', 'x', 3, false],
    ['ends_with(a,b)', '', 'x', 3, false],
    ['starts_with(a,b)', '月😀', '月', 3, true],
    ['ends_with(a,b)', '月😀', '😀', 3, true],
    ['starts_with(a,b)', '😀月', '😀', 3, true],
    ['ends_with(a,b)', '月😀', '月', 3, false],
    ['starts_with(a,b)', 'e\u0301', 'e', 3, true],
    ['ends_with(a,b)', 'e\u0301', '\u0301', 3, true],
    ['starts_with(a,b)', 'é', 'e\u0301', 3, false],
    ['ends_with(a,b)', 'é', '\u0301', 3, false],
    ['starts_with(a,b)', '👨‍👩‍👧‍👦', '👨‍', 3, true],
    ['ends_with(a,b)', '👨‍👩‍👧‍👦', '👧‍👦', 3, true],
    ['starts_with(a,b)', '\0"\\\n', '\0"', 3, true],
    ['ends_with(a,b)', '\0"\\\n', '\\\n', 3, true],
    ['starts_with(a,b)', 0, '', 3, 'invalid_type'],
    ['ends_with(a,b)', '', null, 3, 'invalid_type'],
    ['starts_with(a,b,a)', 'abc', 'a', 4, 'invalid_arity'],
    ['a || ends_with()', 0, null, 2, 0],
    ['a || ends_with()', {}, null, 3, 'invalid_arity'],
    ['starts_with(a,to_number(b))', 0, '1e309', 9, 'invalid_value'],
    ['ends_with(length(a),to_number(b))', 0, '1e309', 3, 'invalid_type'],
    ['starts_with(reverse(a),b)', '月😀', '😀', 7, true],
    ['ends_with(reverse(a),b)', '月😀', '月', 7, true],
    ['a | starts_with(a,b)', {a: '月😀', b: '月'}, 0, 5, true],
    ['a | ends_with(a,b)', {a: '月😀', b: '😀'}, 0, 5, true],
    ['not_null(a,starts_with(a,b))', 'abc', 'a', 5, 'abc'],
    ['starts_with(a,b) && ends_with(a,b)', 'aba', 'a', 7, true],
    ['starts_with(a,b) || ends_with(a,b)', 'aba', 'a', 4, true],
    ['starts_with(a,b)', 'x'.repeat(65536), 'x'.repeat(65536), 3, true],
    ['ends_with(a,b)', 'x'.repeat(65536), 'x'.repeat(65536), 3, true],
    ['starts_with(a,b)', 'x'.repeat(65535) + 'y', 'x'.repeat(65536), 3, false],
    ['ends_with(a,b)', 'y' + 'x'.repeat(65535), 'x'.repeat(65536), 3, false],
    ['starts_with(a,b)', '😀'.repeat(32768), '😀'.repeat(32768), 3, true],
    ['ends_with(a,b)', '😀'.repeat(32768), '😀'.repeat(32768), 3, true],
  ];
  for (const [expression, a, b, required, result] of predicateFixed) {
    const actual = model(expression, clone({a, b}));
    assert.equal(actual.required, required, 'Normative predicate work: ' + expression);
    assert.deepEqual(actual.code ? actual.code : actual.result, result, 'Normative predicate result');
    add(expression, a, b, 'normative-' + scenarios.length, true);
  }
  const probes = [];
  const coverage = {andTaken: 0, andSkipped: 0, orTaken: 0, orSkipped: 0,
    pipes: 0, negations: 0, booleanResults: 0, valueResults: 0, invalidType: 0,
    notNullCalls: 0, notNullFound: 0, notNullAllNull: 0, typeCalls: 0,
    lengthString: 0, lengthArray: 0, lengthObject: 0, lengthInvalid: 0,
    eagerArgumentErrors: 0, arityErrors: 0, invalidArity: 0,
    reverseString: 0, reverseArray: 0, reverseInvalid: 0, arrayElementsCopied: 0,
    numberIdentity: 0, numberRejectedType: 0, numberStringValid: 0,
    numberStringInvalid: 0, numberEarlyRejected: 0, numberOverflow: 0,
    numberScanScalars: 0, invalidValue: 0,
    joinCalls: 0, joinStringResult: 0, joinArgumentInvalid: 0, joinElementInvalid: 0,
    joinElementsVisited: 0, joinOutputUnits: 0,
    startsWithCalls: 0, startsWithMatched: 0, startsWithNotMatched: 0, startsWithInvalid: 0,
    endsWithCalls: 0, endsWithMatched: 0, endsWithNotMatched: 0, endsWithInvalid: 0};
  for (const c of scenarios) {
    const required = interpret(c.expression, c.data, coverage).required;
    for (const budget of [required - 1, required, required + 1]) probes.push(probe(c.expression, c.data, budget, c.label));
  }
  const corpusHash = createHash('sha256').update(JSON.stringify(probes)).digest('hex');
  return {probes, scenarios: scenarios.length, generatedScenarios: generatedScenarios + 128 * (joinCompositions.length + predicateCompositions.length), normativeScenarios: fixed.length + joinFixed.length + predicateFixed.length, seed, corpusHash, coverage};
}
