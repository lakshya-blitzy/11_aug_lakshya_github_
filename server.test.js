const test = require('node:test');
const assert = require('node:assert');

const app = require('./server');

let server;
let baseUrl;

// The suite binds an ephemeral loopback port instead of 3000 so it never
// collides with a running `npm start` and needs no externally started server.
test.before(async () => {
  await new Promise((resolve) => {
    server = app.listen(0, '127.0.0.1', resolve);
  });
  baseUrl = `http://127.0.0.1:${server.address().port}`;
});

test.after(async () => {
  if (!server) return;
  await new Promise((resolve, reject) => {
    server.close((error) => (error ? reject(error) : resolve()));
  });
});

test('GET / responds with Hello world', async () => {
  const response = await fetch(`${baseUrl}/`);

  assert.strictEqual(response.status, 200);
  assert.strictEqual(response.headers.get('content-type'), 'text/html; charset=utf-8');
  assert.strictEqual(await response.text(), 'Hello world');
});

test('GET /good-evening responds with Good evening', async () => {
  const response = await fetch(`${baseUrl}/good-evening`);

  assert.strictEqual(response.status, 200);
  assert.strictEqual(response.headers.get('content-type'), 'text/html; charset=utf-8');
  assert.strictEqual(await response.text(), 'Good evening');
});
