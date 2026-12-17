# 11_aug_lakshya_github_

A small Express HTTP server exposing two GET endpoints that return plain greeting strings: `GET /` responds with `Hello world` and `GET /good-evening` responds with `Good evening`.

## Prerequisites

Node.js 18 or higher. The project declares this floor as `engines.node: ">=18"` in `package.json`.

## Install

```bash
npm install
```

That installs the dependency tree locked in `package-lock.json`, so every install resolves the same exact versions of `express` and its transitive packages.

## Run

```bash
npm start
```

`npm start` runs `node server.js`, which listens on port 3000 by default and prints its startup line:

```text
Server listening on http://localhost:3000
```

Setting the `PORT` environment variable overrides that port without editing source, and the startup line then reports the port in use.

## Test

```bash
npm test
```

`npm test` runs `node --test`, which executes the two tests in `server.test.js`. The suite starts the app on an ephemeral loopback port, so it neither needs nor collides with a server you already have running. It covers both routes: for `GET /` and for `GET /good-evening` it asserts status `200`, the `text/html; charset=utf-8` content type and the exact response body.

## Endpoints

The server exposes exactly these two routes:

| Method | Path | Response body |
| --- | --- | --- |
| `GET` | `/` | `Hello world` |
| `GET` | `/good-evening` | `Good evening` |

Each response has status `200` and `Content-Type: text/html; charset=utf-8`, and neither body ends with a newline. Any path that matches neither route returns Express's default `404`; Express routing is case-insensitive and tolerates a trailing slash, so `/GOOD-EVENING` and `/good-evening/` still serve these greetings.

## Configuration

`PORT` is the only environment variable the server reads. It is optional and non-secret, and it defaults to `3000` when unset. `.env.example` documents it by name with a placeholder value only; nothing loads that file at runtime, so the server runs on its built-in default unless `PORT` is set in the environment.

## Dependencies

The project's only runtime dependency is `express`, pinned exactly to `5.3.0` in `package.json`.
