'use strict';

const http = require('node:http');
const { checkDatabase, checkVault } = require('./lib/checks');

async function runCheck(name, check) {
  try {
    await check();
    return [name, 'ok'];
  } catch (error) {
    // Details go to the log only, so callers learn nothing about the internals.
    console.error(`${name} check failed:`, error.message);
    return [name, 'failed'];
  }
}

function createServer(checks = { database: checkDatabase, vault: checkVault }) {
  return http.createServer(async (request, response) => {
    const send = (status, body) => {
      response.writeHead(status, {
        'Content-Type': 'application/json',
        'Cache-Control': 'no-store',
        'X-Content-Type-Options': 'nosniff',
      });
      response.end(JSON.stringify(body));
    };

    const path = request.url.split('?')[0];
    if (request.method !== 'GET') return send(405, { error: 'method not allowed' });

    // Does not touch dependencies, so a database outage won't restart the app.
    if (path === '/health') return send(200, { status: 'ok' });

    if (path === '/checks') {
      const results = await Promise.all(
        Object.entries(checks).map(([name, check]) => runCheck(name, check)),
      );
      const healthy = results.every(([, result]) => result === 'ok');
      return send(healthy ? 200 : 503, Object.fromEntries(results));
    }

    return send(404, { error: 'not found' });
  });
}

if (require.main === module) {
  const port = process.env.PORT || 8080;
  createServer().listen(port, () => console.log(`Listening on port ${port}`));
}

module.exports = { createServer };
