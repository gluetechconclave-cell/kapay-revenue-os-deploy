'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const html = fs.readFileSync(new URL('../index.html', import.meta.url), 'utf8');
const escStart = html.indexOf('function esc(v){');
const escEnd = html.indexOf('function showMsg', escStart);
const errorStart = html.indexOf('function errorText(err){');
const errorEnd = html.indexOf('function human', errorStart);
if ([escStart, escEnd, errorStart, errorEnd].some((n) => n < 0)) {
  throw new Error('Security helper source markers were not found in index.html');
}
const helpers = vm.runInNewContext(
  html.slice(escStart, escEnd) + '\n' + html.slice(errorStart, errorEnd) + '\n({ esc, errorText })'
);

test('esc encodes HTML metacharacters in untrusted text', () => {
  assert.equal(helpers.esc('<img src=x onerror=alert(1)> & "x" \'y\''), '&lt;img src=x onerror=alert(1)&gt; &amp; &quot;x&quot; &#39;y&#39;');
});

test('esc safely handles nullish and non-string values', () => {
  assert.equal(helpers.esc(null), '');
  assert.equal(helpers.esc(42), '42');
});

test('known authentication and authorization errors are user-safe', () => {
  assert.match(helpers.errorText({ message: 'Invalid login credentials' }), /Неверный адрес/);
  assert.match(helpers.errorText({ message: 'row-level security policy violation' }), /Недостаточно прав/);
});

test('unknown backend errors do not leak raw implementation details', () => {
  const raw = 'column private_bank_token does not exist; SQLSTATE 42703';
  const message = helpers.errorText({ message: raw });
  assert.doesNotMatch(message, /private_bank_token|SQLSTATE|42703/);
  assert.match(message, /Повторите попытку/);
});
