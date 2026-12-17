# Express.js tutorial server

A single Express app serving two greeting endpoints: `GET /` responds with `Hello world` and `GET /good-evening` responds with `Good evening`.

## Prerequisites

Node.js 18 or higher. The project declares this floor as `engines.node: ">=18"` in `package.json`.

## Install

```bash
npm install
```

That installs the project's only runtime dependency, Express 5.3.0, which is pinned exactly in `package.json` and locked in `package-lock.json`.

## Run

```bash
npm start
```

`npm start` runs `node server.js`, and the server prints its startup line:

```text
Server listening on http://localhost:3000
```

It listens on port 3000 by default. Set `PORT` to listen on a different port instead:

```bash
PORT=4300 npm start
```

which prints `Server listening on http://localhost:4300`. `PORT` is optional and non-secret, and it is the only environment variable the server reads; it is documented with its default in `.env.example`. Nothing loads `.env.example` at runtime, so with `PORT` unset the server stays on port 3000.

## Test

```bash
npm test
```

`npm test` runs `node --test`, which executes the two tests in `server.test.js`. The suite starts the app on an ephemeral loopback port, so it neither needs nor collides with a server you already have running:

```text
> node --test

# Subtest: GET / responds with Hello world
ok 1 - GET / responds with Hello world
# Subtest: GET /good-evening responds with Good evening
ok 2 - GET /good-evening responds with Good evening
1..2
# tests 2
# pass 2
# fail 0
```

(Elided above: the first `npm` banner line naming the package and version, the `TAP version 13` line, the per-test duration blocks and the trailing summary counters.)

## Endpoints

The server exposes exactly these two routes:

| Method | Path | Response body |
| --- | --- | --- |
| `GET` | `/` | `Hello world` |
| `GET` | `/good-evening` | `Good evening` |

Each response has status `200` and `Content-Type: text/html; charset=utf-8`, and neither body ends with a newline.
