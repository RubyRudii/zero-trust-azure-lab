'use strict';

const sql = require('mssql');

const TIMEOUT_MS = 5000;

// Reads one row using the app's managed identity. No password is involved.
async function checkDatabase(env = process.env) {
  const pool = new sql.ConnectionPool({
    server: env.SQL_SERVER,
    database: env.SQL_DATABASE,
    connectionTimeout: TIMEOUT_MS,
    requestTimeout: TIMEOUT_MS,
    options: { encrypt: true, trustServerCertificate: false },
    authentication: {
      type: 'azure-active-directory-msi-app-service',
      options: { clientId: env.AZURE_CLIENT_ID },
    },
  });

  try {
    await pool.connect();
    const result = await pool.request().query('SELECT TOP (1) message FROM dbo.lab_status');
    if (result.recordset.length === 0) throw new Error('dbo.lab_status is empty');
  } finally {
    await pool.close();
  }
}

// App Service provides this local endpoint, so getting a token needs no
// outbound network access.
async function getVaultToken(env) {
  const url = new URL(env.IDENTITY_ENDPOINT);
  url.searchParams.set('api-version', '2019-08-01');
  url.searchParams.set('resource', 'https://vault.azure.net');
  url.searchParams.set('client_id', env.AZURE_CLIENT_ID);

  const response = await fetch(url, {
    headers: { 'X-IDENTITY-HEADER': env.IDENTITY_HEADER },
    signal: AbortSignal.timeout(TIMEOUT_MS),
  });
  if (!response.ok) throw new Error(`Identity endpoint returned ${response.status}`);
  return (await response.json()).access_token;
}

// Lists secret names, which proves both the private route and the role work.
async function checkVault(env = process.env) {
  const token = await getVaultToken(env);
  const response = await fetch(new URL('/secrets?api-version=7.4', env.KEY_VAULT_URL), {
    headers: { Authorization: `Bearer ${token}` },
    signal: AbortSignal.timeout(TIMEOUT_MS),
  });
  if (!response.ok) throw new Error(`Key Vault returned ${response.status}`);
}

module.exports = { checkDatabase, checkVault };
