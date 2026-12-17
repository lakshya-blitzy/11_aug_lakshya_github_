#!/usr/bin/env bash
#
# verify-env.sh - verify this project's environment and prove that no supplied
# secret has leaked into the repository, without ever disclosing a value.
#
# No rendered form of a supplied secret is ever produced: the values of
# A_API_TOKEN, B_DB_PASSWORD and Z_UNUSED_KEY are never printed, encoded,
# hashed, written to a file or placed on a command line (every local process
# can read /proc/<pid>/cmdline). They are read only inside the node process
# that searches for them, and only its verdict is reported.
#
# Usage:  bash scripts/verify-env.sh
# Knob:   VERIFY_PORT=<port>  port the startup check binds (default: a free port)
# Exit:   0 when every check passes, 1 when any check fails
#
# Checks
#   1  Presence and consumption: PORT, NODE_ENV, A_API_TOKEN, B_DB_PASSWORD and
#      Z_UNUSED_KEY, each reported set or unset with whether project code reads
#      it, plus the port the server would resolve (non-secret).
#   2  Startup output shape: exactly one line
#      `Server listening on http://localhost:<requested port>`, empty stderr,
#      and no rendering of a supplied secret in either stream.
#   3  Disclosure scan: no rendering of a supplied secret - verbatim, base64 or
#      base64url, padded or unpadded, character-spaced, hex, sha256 hex, sha256
#      base64 - appears in any tracked file.

set -uo pipefail

readonly BOOT_TIMEOUT_SECONDS=15
readonly CONFIG_NAMES=('A_API_TOKEN' 'B_DB_PASSWORD' 'NODE_ENV' 'PORT' 'Z_UNUSED_KEY')
readonly SECRET_NAMES=('A_API_TOKEN' 'B_DB_PASSWORD' 'Z_UNUSED_KEY')

if [ "$#" -gt 0 ]; then
  printf 'verify-env.sh: takes no arguments (got: %s)\n' "$*" >&2
  printf 'usage: bash scripts/verify-env.sh   (VERIFY_PORT=<port> sets the startup-check port)\n' >&2
  exit 1
fi

repo_root=$(cd "$(dirname "$0")/.." && pwd) || {
  printf 'verify-env.sh: cannot resolve the repository root from %s\n' "$0" >&2
  exit 1
}
cd "$repo_root" || {
  printf 'verify-env.sh: cannot enter %s\n' "$repo_root" >&2
  exit 1
}

for required_command in node git timeout mktemp; do
  command -v "$required_command" >/dev/null 2>&1 || {
    printf 'verify-env.sh: required command not found: %s\n' "$required_command" >&2
    exit 1
  }
done

VERIFY_ENV_SECRET_NAMES=$(IFS=,; printf '%s' "${SECRET_NAMES[*]}")
readonly VERIFY_ENV_SECRET_NAMES
export VERIFY_ENV_SECRET_NAMES

# The scan program is passed on the command line, never a value: it reads the
# secrets from its own environment and reports only verdicts, paths and counts.
read -r -d '' SCAN_PROGRAM <<'NODE' || true
'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const { execFileSync } = require('node:child_process');

const mode = process.argv[1];
const targets = process.argv.slice(2);
const names = (process.env.VERIFY_ENV_SECRET_NAMES || '').split(',').filter(Boolean);

if (mode !== 'tracked' && mode !== 'streams') {
  process.stderr.write(`scan: unknown mode "${mode || ''}"\n`);
  process.exit(2);
}

// Every rendering the masking checks are expected to miss.
function renderings(value) {
  const bytes = Buffer.from(value, 'utf8');
  const standard = bytes.toString('base64');
  const urlSafe = standard.replace(/\+/g, '-').replace(/\//g, '_');
  const digest = crypto.createHash('sha256').update(bytes).digest();
  const forms = [
    ['base64', standard],
    ['base64-unpadded', standard.replace(/=+$/, '')],
    ['base64url', urlSafe],
    ['base64url-unpadded', urlSafe.replace(/=+$/, '')],
    ['character-spaced', value.split('').join(' ')],
    ['hex', bytes.toString('hex')],
    ['sha256-hex', digest.toString('hex')],
    ['sha256-base64', digest.toString('base64')],
  ];
  // A short secret can be an ordinary word, so only the verbatim form needs a
  // length floor; an encoded form of any value is long enough to be meaningful.
  if (value.length >= 8) forms.unshift(['verbatim', value]);
  return forms.filter(([, text]) => text.length > 0);
}

function occurrences(haystack, needle) {
  let count = 0;
  for (let at = haystack.indexOf(needle); at !== -1; at = haystack.indexOf(needle, at + needle.length)) {
    count += 1;
  }
  return count;
}

function trackedFiles() {
  const listing = execFileSync('git', ['ls-files', '-z'], { maxBuffer: 1 << 28 });
  return listing.toString('utf8').split('\0').filter(Boolean).sort();
}

function readAll(files) {
  const contents = [];
  let complete = true;
  for (const file of files) {
    let stats;
    try {
      stats = fs.statSync(file);
    } catch (error) {
      process.stdout.write(`   ${file}: cannot be read (${error.code || 'error'}) - scan incomplete\n`);
      complete = false;
      continue;
    }
    // A tracked directory (a gitlink) holds no bytes of this tree's content.
    if (!stats.isFile()) continue;
    try {
      contents.push([file, fs.readFileSync(file)]);
    } catch (error) {
      process.stdout.write(`   ${file}: cannot be read (${error.code || 'error'}) - scan incomplete\n`);
      complete = false;
    }
  }
  return { contents, complete };
}

const files = (mode === 'tracked' ? trackedFiles() : targets).slice().sort();
const { contents, complete } = readAll(files);
const findings = [];

for (const name of names) {
  const value = process.env[name];
  if (!value) {
    process.stdout.write(`   ${name} unset - skipped (nothing to scan)\n`);
    continue;
  }

  const forms = renderings(value);
  let found = 0;
  for (const [form, text] of forms) {
    const needle = Buffer.from(text, 'utf8');
    for (const [file, bytes] of contents) {
      const count = occurrences(bytes, needle);
      if (count > 0) {
        found += 1;
        findings.push([name, form, file, count]);
      }
    }
  }

  const verbatimNote = value.length < 8 ? ' (verbatim form too short to scan - skipped)' : '';
  const verdict = found === 0 ? 'clean' : 'FOUND';
  process.stdout.write(
    `   ${name} ${verdict} - ${forms.length} renderings scanned against ${contents.length} file(s)${verbatimNote}\n`,
  );
}

findings.sort((left, right) => left.join(' ').localeCompare(right.join(' ')));
for (const [name, form, file, count] of findings) {
  process.stdout.write(`   ${name} ${form} rendering in ${file} - ${count} occurrence(s)\n`);
}

if (mode === 'tracked') {
  const offending = new Set(findings.map((finding) => finding[2]));
  process.stdout.write(
    findings.length === 0
      ? `   no supplied value found in ${contents.length} tracked files\n`
      : `   FAILED - a supplied value rendering is committed in ${offending.size} tracked file(s)\n`,
  );
}

process.exit(findings.length === 0 && complete ? 0 : 1);
NODE

out_file=''
err_file=''
server_pid=''

stop_server() {
  if [ -n "$server_pid" ] && kill -0 "$server_pid" 2>/dev/null; then
    kill "$server_pid" 2>/dev/null
    wait "$server_pid" 2>/dev/null
  fi
  server_pid=''
}

cleanup() {
  stop_server
  if [ -n "$out_file" ]; then rm -f -- "$out_file"; fi
  if [ -n "$err_file" ]; then rm -f -- "$err_file"; fi
}
trap cleanup EXIT
trap 'exit 1' INT TERM

check_presence() {
  printf '== 1. Presence and consumption (names only - no value is printed)\n'

  local name state reader note resolved
  for name in "${CONFIG_NAMES[@]}"; do
    if [ -n "${!name-}" ]; then state='set'; else state='unset'; fi

    if [ "$name" = 'PORT' ]; then
      # The server's own expression, run against the same environment.
      if ! resolved=$(node -e 'process.stdout.write(String(Number(process.env.PORT) || 3000))'); then
        printf '   FAIL could not evaluate the port the server would resolve\n'
        return 1
      fi
      reader='reads it'
      if [ "$state" = 'set' ]; then
        note="resolved port ${resolved} (Number(PORT) || 3000; PORT override in effect)"
      else
        note="resolved port ${resolved} (Number(PORT) || 3000; default applied)"
      fi
      printf '   %-14s %-6s %-26s %s\n' "$name" "$state" "$reader" "$note"
    else
      printf '   %-14s %-6s %s\n' "$name" "$state" 'not read by project code'
    fi
  done

  return 0
}

check_startup_shape() {
  printf '\n== 2. Startup output shape\n'

  local port port_source wait_status failures line_count startup_line names_pattern
  if [ -n "${VERIFY_PORT-}" ]; then
    port=$VERIFY_PORT
    port_source='VERIFY_PORT'
    case "$port" in
      ''|*[!0-9]*)
        printf '   FAIL VERIFY_PORT must be a port number, got "%s"\n' "$port"
        return 1
        ;;
    esac
    if [ "$port" -lt 1 ] || [ "$port" -gt 65535 ]; then
      printf '   FAIL VERIFY_PORT must be between 1 and 65535, got %s\n' "$port"
      return 1
    fi
  else
    if ! port=$(node -e '
      const net = require("node:net");
      const probe = net.createServer();
      probe.on("error", () => process.exit(1));
      probe.listen(0, "127.0.0.1", () => {
        const chosen = probe.address().port;
        probe.close(() => process.stdout.write(String(chosen)));
      });
    '); then
      printf '   FAIL could not determine a free port; set VERIFY_PORT to one\n'
      return 1
    fi
    port_source='probed free port'
  fi

  out_file=$(mktemp "${TMPDIR:-/tmp}/verify-env-stdout.XXXXXX") || {
    printf '   FAIL cannot create a temporary file in %s\n' "${TMPDIR:-/tmp}"
    out_file=''
    return 1
  }
  err_file=$(mktemp "${TMPDIR:-/tmp}/verify-env-stderr.XXXXXX") || {
    printf '   FAIL cannot create a temporary file in %s\n' "${TMPDIR:-/tmp}"
    return 1
  }

  PORT="$port" node server.js >"$out_file" 2>"$err_file" &
  server_pid=$!

  # Bounded wait: the process reports on stdout or stderr, or exits.
  timeout "$BOOT_TIMEOUT_SECONDS" bash -c '
    while :; do
      [ -s "$1" ] && exit 0
      [ -s "$2" ] && exit 0
      kill -0 "$3" 2>/dev/null || exit 0
      sleep 0.05
    done
  ' verify-env-boot-wait "$out_file" "$err_file" "$server_pid"
  wait_status=$?
  stop_server

  failures=0
  printf '   ..   bound port %s (%s)\n' "$port" "$port_source"

  if [ "$wait_status" -eq 124 ]; then
    printf '   FAIL the server wrote nothing within %s s\n' "$BOOT_TIMEOUT_SECONDS"
    failures=1
  fi

  if [ -s "$err_file" ]; then
    failures=1
    if grep -q 'EADDRINUSE' "$err_file"; then
      printf '   FAIL port %s is already in use - stop that listener or run with VERIFY_PORT=<free port>\n' "$port"
    elif grep -q 'Cannot find module' "$err_file"; then
      printf '   FAIL the server could not start (a module is missing) - run npm ci first\n'
    else
      printf '   FAIL stderr was not empty (%s non-blank line(s)); its content is not reproduced here\n' \
        "$(grep -c . "$err_file" || true)"
    fi
  else
    printf '   ok   stderr is empty\n'
  fi

  line_count=$(awk 'END { print NR }' "$out_file")
  if [ "$line_count" -eq 1 ]; then
    startup_line=$(head -n 1 "$out_file")
    if [[ "$startup_line" =~ ^Server\ listening\ on\ http://localhost:([0-9]+)$ ]]; then
      if [ "${BASH_REMATCH[1]}" = "$port" ]; then
        printf '   ok   stdout is exactly one line: %s\n' "$startup_line"
      else
        failures=1
        printf '   FAIL the startup line names port %s, not the requested %s\n' "${BASH_REMATCH[1]}" "$port"
      fi
    else
      failures=1
      printf '   FAIL stdout is not the startup line "Server listening on http://localhost:<port>"; its content is not reproduced here\n'
    fi
  else
    failures=1
    printf '   FAIL stdout must hold exactly one line, found %s\n' "$line_count"
  fi

  names_pattern=$(IFS='|'; printf '%s' "${SECRET_NAMES[*]}")
  if grep -qE "(^|[^A-Za-z0-9_])(${names_pattern})=" "$out_file" "$err_file"; then
    failures=1
    printf '   FAIL a supplied secret name is assigned a value in the server output\n'
  else
    printf '   ok   no supplied secret name is assigned a value in either stream\n'
  fi

  if node -e "$SCAN_PROGRAM" streams "$out_file" "$err_file"; then
    printf '   ok   no supplied value rendering in either stream\n'
  else
    failures=1
    printf '   FAIL a supplied value rendering appears in the server output\n'
  fi

  return "$failures"
}

check_disclosure_scan() {
  printf '\n== 3. Disclosure scan over tracked files\n'
  node -e "$SCAN_PROGRAM" tracked
}

status=0
check_presence || status=1
check_startup_shape || status=1
check_disclosure_scan || status=1

printf '\n== Verdict\n'
if [ "$status" -eq 0 ]; then
  printf 'PASS - all three checks passed\n'
else
  printf 'FAIL - at least one check failed\n'
fi
exit "$status"
