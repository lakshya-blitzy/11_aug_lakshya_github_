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

Setting `PORT` to a port number overrides that port without editing source, and the startup line then reports the port in use. A value that `Number()` reads as zero or as not-a-number — `PORT=abc`, `PORT=0`, or an empty value — is discarded, so the server keeps the default `3000` (`Number(process.env.PORT) || 3000`). A value it reads as a number that is not a bindable port — negative, fractional, or above `65535` — is not discarded: the server exits `1` with `ERR_SOCKET_BAD_PORT` instead of starting.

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

## Environment variables and secrets

Five names make up the configuration of this build. Each line below states what the name is for and whether the application's own code reads it; no secret's value is recorded in this repository.

- `PORT` — the only variable the server reads. It is optional and non-secret, it selects the TCP port the server binds, `server.js` reads it once at startup inside the listen guard, and it defaults to `3000` when unset.
- `NODE_ENV` — not set by this repository. Express consults it internally to choose its development or production error output; neither route's behaviour depends on it.
- `A_API_TOKEN` — supplied to this build environment for its own setup verification. Nothing in this project's application reads it; `scripts/verify-env.sh` reads it in memory only, to scan tracked files for a disclosed value, and never prints or records it. It is never to be wired into the server, the tests or the install.
- `B_DB_PASSWORD` — supplied to this build environment for its own setup verification. Nothing in this project's application reads it, there is no database login for it to serve, and `scripts/verify-env.sh` reads it in memory only, to scan tracked files for a disclosed value, never printing or recording it. It is never to be wired in.
- `Z_UNUSED_KEY` — supplied to this build environment and used by none of it. Nothing in this project's application reads it; `scripts/verify-env.sh` reads it in memory only, to scan tracked files for a disclosed value, and never prints or records it. It is never to be wired in.

`.env.example` documents `PORT` by name with the real non-secret default `3000`, the value the server falls back to when the variable is unset, and names the three supplied secrets only to record that they must never be wired in. Nothing loads that file at runtime, so the server runs on its built-in default unless `PORT` is set in the environment.

The policy this repository follows: variable and secret **names, purposes and non-secret defaults only** — never a value, a digest or an encoded form of one, and never a dump of the process environment. `docs/ENV_SETUP.md` is the canonical inventory of the five names and the reproduction guide a new developer follows.

## Verifying the environment

```bash
bash scripts/verify-env.sh
```

Passing output reports one line per name giving its `set`/`unset` state and whether project code reads it, then boots the server and shows exactly one startup line — `Server listening on http://localhost:<port>`, with an empty stderr — and finally prints a scan verdict that no supplied value appears in any tracked file. Its final `== Verdict` block reads `PASS - all three checks passed` and the script exits `0` when every check passes; if any check fails the block reads `FAIL - at least one check failed` and the script exits `1`.

The scan reads the repository's tracked files, covers every encoded and hashed form of a supplied value — base64 and base64url, padded and unpadded, character-spaced, hex, sha256 hex and sha256 base64 — and covers the verbatim form only for values of at least eight characters, because a shorter verbatim string cannot be told apart from ordinary text.

A raw `env` or `printenv` transcript is deliberately not reproduced here: it is a transcript of the whole process environment rather than of this project's configuration, and reproducing it would print every value the process holds.

## Dependencies

The project's only runtime dependency is `express`, pinned exactly to `5.3.0` in `package.json`.
