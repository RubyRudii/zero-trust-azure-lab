'use strict';

const assert = require('node:assert/strict');
const http = require('node:http');
const { test } = require('node:test');
const { createServer } = require('../server');
const { checkVault } = require('../lib/checks');

async function listen(t, server) {
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  t.after(() => server.close());
  return `http://127.0.0.1:${server.address().port}`;
}

const pass = async () => {};
const fail = async () => {
  throw new Error('Login failed for sql-secret-name');
};

test('health does not depend on the database or vault', async (t) => {
  const url = await listen(t, createServer({ database: fail, vault: fail }));
  assert.equal((await fetch(`${url}/health`)).status, 200);
});

test('checks reports success', async (t) => {
  const url = await listen(t, createServer({ database: pass, vault: pass }));
  const response = await fetch(`${url}/checks`);
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { database: 'ok', vault: 'ok' });
});

test('checks reports failure without leaking details', async (t) => {
  t.mock.method(console, 'error', () => {});
  const url = await listen(t, createServer({ database: fail, vault: pass }));
  const response = await fetch(`${url}/checks`);
  const body = await response.text();
  assert.equal(response.status, 503);
  assert.deepEqual(JSON.parse(body), { database: 'failed', vault: 'ok' });
  assert.doesNotMatch(body, /sql-secret-name/);
});

test('unknown paths and methods are refused', async (t) => {
  const url = await listen(t, createServer({ database: pass, vault: pass }));
  assert.equal((await fetch(`${url}/admin`)).status, 404);
  assert.equal((await fetch(`${url}/checks`, { method: 'POST' })).status, 405);
});

test('vault check signs in with the managed identity', async (t) => {
  let vaultStatus = 200;
  const azure = await listen(t, http.createServer((request, response) => {
    const url = new URL(request.url, 'http://localhost');
    if (url.pathname === '/token') {
      assert.equal(request.headers['x-identity-header'], 'header-value');
      assert.equal(url.searchParams.get('client_id'), 'client-id');
      assert.equal(url.searchParams.get('resource'), 'https://vault.azure.net');
      return response.end(JSON.stringify({ access_token: 'test-token' }));
    }
    assert.equal(url.pathname, '/secrets');
    assert.equal(request.headers.authorization, 'Bearer test-token');
    response.statusCode = vaultStatus;
    return response.end('{}');
  }));
  const env = {
    AZURE_CLIENT_ID: 'client-id',
    IDENTITY_ENDPOINT: `${azure}/token`,
    IDENTITY_HEADER: 'header-value',
    KEY_VAULT_URL: `${azure}/`,
  };

  await checkVault(env);
  vaultStatus = 403;
  await assert.rejects(checkVault(env), /403/);
});
