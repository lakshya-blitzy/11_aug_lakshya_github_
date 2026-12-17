const test = require('node:test');
const assert = require('node:assert');

const app = require('./server');

let server;
let baseUrl;

// The suite binds an ephemeral loopback port instead of 3000 so it never
// collides with a running `npm start` and needs no externally started server.
test.before(async () => {
  // Express delivers a bind failure to this callback's error argument, so the
  // hook must reject with it; the listener is recorded only once it is bound.
  server = await new Promise((resolve, reject) => {
    const listener = app.listen(0, '127.0.0.1', (error) => {
      if (error) {
        reject(error);
        return;
      }
      resolve(listener);
    });
  });

  const address = server.address();
  assert.ok(address, 'the test listener must report the bound address');
  baseUrl = `http://127.0.0.1:${address.port}`;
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
