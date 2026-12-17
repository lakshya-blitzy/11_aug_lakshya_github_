# Environment setup

This document records the exact environment configuration of this build — every environment variable and supplied secret, by name — together with the commands that reproduce the build and their observable results, so a new developer can stand up the same server and see the same output.

## Value policy

This project records variable and secret **names, purposes and non-secret defaults only**. No secret value, digest, base64/hex/character-spaced rendering, `env` or `printenv` transcript, or `process.env` dump is recorded anywhere in this repository, because a secret's value is not the project's to publish: a committed value is readable by every clone, and a digest or an encoded rendering still carries it. What the team verifies is **presence**, not value — whether a name is set in the environment and whether project code consumes it. Nothing in this project reads a credential, so no secret's value is needed to reproduce the build.

## Inventory

Five names make up this build's environment configuration: the one variable the server reads, the one Express consults internally, and the three secrets supplied to this build environment.

| Name | Read by project code | Purpose | Required | Credential | Repository default | State in this build environment |
|---|---|---|---|---|---|---|
| `PORT` | `server.js:15`, once at startup, inside `if (require.main === module)` | The TCP port the HTTP server binds | No | No | `3000`, from `Number(process.env.PORT) \|\| DEFAULT_PORT` (`server.js:4`) | unset — the server falls back to `3000` |
| `NODE_ENV` | Not read by project code; Express consults it internally (`node_modules/express/lib/application.js:91`) | Express's `env` setting and error-detail behaviour only; no route depends on it | No | No | none — the repository sets no value | unset |
| `A_API_TOKEN` | Not read by any project code | Supplied to this build environment for its own setup verification; belongs to no application feature | No | Yes | none | set (presence only — never its value) |
| `B_DB_PASSWORD` | Not read by any project code | Supplied to this build environment for its own setup verification; belongs to no application feature | No | Yes | none | set (presence only — never its value) |
| `Z_UNUSED_KEY` | Not read by any project code | Supplied to this build environment and used by none of it; belongs to no application feature | No | Yes | none | set (presence only — never its value) |

No other environment variable is read by this project. Searching the project's executable files for every environment read, console write and configuration loader finds exactly three sites, all in `server.js`: `Number(process.env.PORT) || DEFAULT_PORT` reads the port, the bind-failure branch writes the failure message, and the listen callback writes the startup line. There is no `.env` loader, no `printenv` call and no `process.env` dump:

```bash
grep -nE "process\.env|printenv|dotenv|console\.(log|error)" server.js server.test.js
```

The application also reads no credential of any kind: there is no database, no outbound authenticated call and no request-time configuration read beyond `PORT`. None of the three supplied names appears in the code the server runs:

```bash
grep -nE "A_API_TOKEN|B_DB_PASSWORD|Z_UNUSED_KEY" server.js server.test.js package.json
```

The three secrets are therefore present in the environment and consumed by nothing, which is why their state above is presence alone. `.env.example` lists `PORT` by name with the real non-secret default `3000` and names the three supplied secrets only to record that they must never be wired in; nothing loads that file at runtime.

## Reproduce this build

### Runtime

`package.json` declares the runtime floor as `engines.node: ">=18"`. This build ran on `node v22.24.0` with `npm 11.21.3`; `node -v` and `npm -v` report the versions in use. Node runs the source directly — there is no compile, transpile, lint, format or type-check step in this project.

### Install

```bash
npm ci
```

That installs exactly the dependency tree locked in `package-lock.json` — `express` `5.3.0` pinned exactly, plus its transitive packages — without rewriting the lockfile; `npm install` resolves the same tree from that lockfile. Expected result: the install completes and reports `found 0 vulnerabilities`.

### Run

```bash
npm start
```

`npm start` runs `node server.js`. The server itself prints exactly one stdout line and writes nothing to stderr; with `PORT` unset it binds its default port `3000`:

```text
Server listening on http://localhost:3000
```

npm prints its own `> 11_aug_lakshya_github_@1.0.0 start` and `> node server.js` banner above that line, so `npm start` shows the banner followed by the single server line. The line reports the resolved port, so overriding `PORT` changes the number in it and nothing else. A port that cannot be bound instead prints `Failed to listen on port <port>: EADDRINUSE` and exits non-zero.

### Test

```bash
npm test
```

`npm test` runs `node --test` over `server.test.js`, which starts the exported application on an ephemeral loopback port, so the suite neither needs nor collides with a server you already have running. Expected result: `# tests 2`, `# pass 2`, `# fail 0`.

### Static and security checks

```bash
node --check server.js
node --check server.test.js
npm audit --omit=dev
```

Both parse checks exit `0` and print nothing — together they are the project's only static gate. `npm audit --omit=dev` reports `found 0 vulnerabilities`.

## Run on a shared host

Many agents share this build host, so override the port rather than taking the default:

```bash
PORT=$((4300 + 10 * CLONE_INDEX)) node server.js
```

The same value works through `npm start`. Success is the same single startup line carrying the overridden port, for example `Server listening on http://localhost:4300`, with empty stderr.

Capture the pid when you launch the server, and stop it by killing that literal pid:

```bash
node server.js & pid=$!
kill "$pid"
```

`npm start` forks npm → sh → node, so killing npm or the shell can leave node holding the port: resolve the owner from the listening socket's inode in `/proc/net/tcp` and `/proc/net/tcp6` through `/proc/<pid>/fd`, then kill that literal pid. Never kill by process name or pattern, because every agent on this host shares it; `lsof`, `ss` and `netstat` are not installed here.

## Verify the environment

```bash
bash scripts/verify-env.sh
```

That executable check reports each name's presence, checks the startup output, and scans the tree for any disclosed value — the value-free way the team confirms a setup. The project `README.md` documents the same procedure.
