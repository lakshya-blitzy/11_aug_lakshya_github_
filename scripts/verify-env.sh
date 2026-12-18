#!/usr/bin/env bash
#
# verify-env.sh - verify this project's environment and prove that no supplied
# secret has leaked into the repository, without ever disclosing a value.
#
# No rendered form of a supplied secret is ever produced: the values of
# A_API_TOKEN, B_DB_PASSWORD and Z_UNUSED_KEY are never printed, encoded,
# hashed, written to a file or placed on a command line (every local process
# can read /proc/<pid>/cmdline). The disclosure scan reads them inside one
# node process and reports only its verdicts; check 1 additionally tests in the
# shell whether each name is set, and reports only `set` or `unset`.
#
# Usage:  bash scripts/verify-env.sh
# Knob:   VERIFY_PORT=<port>  port the startup check binds (default: a free port)
# Exit:   0 when every check passes, 1 when any check fails
#
# Checks
#   1  Presence and consumption: PORT, NODE_ENV, A_API_TOKEN, B_DB_PASSWORD and
#      Z_UNUSED_KEY, each reported set or unset with who reads it - the server
#      for PORT, Express for NODE_ENV, the disclosure scan in memory only for
#      the three secrets - plus the port the server would resolve and whether
#      that port is in the bindable range 1-65535 (non-secret).
#   2  Startup output shape: exactly one line
#      `Server listening on http://localhost:<requested port>`, empty stderr,
#      and no rendering of a supplied secret in either stream.
#   3  Disclosure scan: no rendering of a supplied secret - base64 or base64url,
#      padded or unpadded, character-spaced, hex, sha256 hex, sha256 base64, and
#      the verbatim value itself when it is at least 8 characters long, because
#      a shorter verbatim string cannot be told apart from ordinary text -
#      appears in any tracked file.

set -uo pipefail

readonly BOOT_TIMEOUT_SECONDS=15
readonly MAX_BOOT_ATTEMPTS=3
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

// An empty list would compare nothing and still print a clean summary, which
// must never be read as a scan that found nothing.
if (names.length === 0) {
  process.stderr.write('scan: the secret-name list is empty - refusing to report a scan verdict\n');
  process.exit(2);
}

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
  let listing;
  try {
    listing = execFileSync('git', ['ls-files', '-z'], {
      maxBuffer: 1 << 28,
      // git's diagnostic must not be inherited: it is reported as the one line
      // below instead of a node stack and a raw byte dump.
      stdio: ['ignore', 'pipe', 'pipe'],
    });
  } catch (error) {
    const stderr = String(error.stderr || '');
    const reason = stderr.split('\n').map((line) => line.trim()).find(Boolean) || String(error.code || 'git ls-files failed');
    process.stdout.write(`   FAIL cannot enumerate the tracked files for the disclosure scan (${reason})\n`);
    process.stdout.write('   the disclosure scan needs a git checkout - run this check from a clone of this repository\n');
    process.exit(1);
  }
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

if (mode === 'streams') {
  process.stdout.write(
    findings.length === 0
      ? `   no supplied value rendering found in ${contents.length} stream file(s)\n`
      : `   FAILED - a supplied value rendering appears in ${contents.length} stream file(s)\n`,
  );
}

process.exit(findings.length === 0 && complete ? 0 : 1);
NODE

# A capture that came out empty would run `node -e ''` and exit 0 printing
# nothing, which must never be read as a clean scan.
if [ -z "${SCAN_PROGRAM//[[:space:]]/}" ]; then
  printf 'verify-env.sh: the disclosure-scan program came out empty - refusing to report a scan verdict\n' >&2
  exit 1
fi

# A scan that reported no verdict for a name it was given skipped that secret,
# so its remaining clean lines would be vacuously green.
scan_covered_every_secret_name() {
  local scan_output=$1 name
  for name in "${SECRET_NAMES[@]}"; do
    if ! grep -qE "^   ${name} (clean|FOUND|unset) - " <<<"$scan_output"; then
      printf '   FAIL the disclosure scan reported no verdict for %s\n' "$name"
      return 1
    fi
  done
  return 0
}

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

# Ask the kernel for a free port: bind port 0 on loopback, read what it gave,
# then close it. Another process can take the port in the moment between the
# probe and the server's own bind, so check 2 re-probes and boots again when
# that happens.
probe_free_port() {
  node -e '
    const net = require("node:net");
    const probe = net.createServer();
    probe.on("error", () => process.exit(1));
    probe.listen(0, "127.0.0.1", () => {
      const chosen = probe.address().port;
      probe.close(() => process.stdout.write(String(chosen)));
    });
  '
}

check_presence() {
  printf '== 1. Presence and consumption (names only - no value is printed)\n'

  local name state reader note resolved resolution supplied bindable failures
  failures=0
  for name in "${CONFIG_NAMES[@]}"; do
    if [ -n "${!name-}" ]; then state='set'; else state='unset'; fi

    if [ "$name" = 'PORT' ]; then
      # The server's own expression and its own bindability rule, run against
      # the same environment: the resolved number, whether PORT supplied it,
      # and whether the server could bind it at all (non-secret).
      if ! resolution=$(node -e '
        const fromOverride = Boolean(Number(process.env.PORT));
        const resolved = Number(process.env.PORT) || 3000;
        const bindable = Number.isInteger(resolved) && resolved >= 1 && resolved <= 65535;
        process.stdout.write(`${resolved} ${fromOverride ? 1 : 0} ${bindable ? 1 : 0}`);
      '); then
        printf '   FAIL could not evaluate the port the server would resolve\n'
        return 1
      fi
      read -r resolved supplied bindable <<<"$resolution"
      reader='reads it'
      if [ "$supplied" -eq 1 ]; then
        note="resolved port ${resolved} (Number(PORT) || 3000; PORT override in effect)"
      else
        note="resolved port ${resolved} (Number(PORT) || 3000; default applied)"
      fi
      printf '   %-14s %-6s %-26s %s\n' "$name" "$state" "$reader" "$note"
      if [ "$bindable" -ne 1 ]; then
        printf '   FAIL resolved port %s is not bindable - the server needs an integer port between 1 and 65535\n' "$resolved"
        failures=1
      fi
    elif [ "$name" = 'NODE_ENV' ]; then
      printf '   %-14s %-6s %-26s %s\n' "$name" "$state" 'Express reads it' \
        'project code does not read it; Express consults it internally for its error output'
    else
      printf '   %-14s %-6s %-26s %s\n' "$name" "$state" 'scan reads it' \
        'read in memory only by the disclosure scan; never printed or recorded'
    fi
  done

  return "$failures"
}

check_startup_shape() {
  printf '\n== 2. Startup output shape\n'

  local port port_raw port_source wait_status failures line_count startup_line names_pattern stream_scan stream_status
  if [ -n "${VERIFY_PORT-}" ]; then
    port_raw=$VERIFY_PORT
    port_source='VERIFY_PORT'
    case "$port_raw" in
      ''|*[!0-9]*)
        printf '   FAIL VERIFY_PORT must be a port number, got "%s"\n' "$port_raw"
        return 1
        ;;
    esac
    # Normalise once, so a zero-padded value reaches both the range check and
    # the startup-line comparison as the number the server resolves.
    port=$((10#$port_raw))
    if [ "$port" -lt 1 ] || [ "$port" -gt 65535 ]; then
      printf '   FAIL VERIFY_PORT must be between 1 and 65535, got %s\n' "$port_raw"
      return 1
    fi
  else
    if ! port=$(probe_free_port); then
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

  local attempt taken_port
  attempt=0
  while :; do
    attempt=$((attempt + 1))
    : >"$out_file"
    : >"$err_file"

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

    # A probed port can be taken between the probe and this bind, so re-probe
    # and boot again instead of failing a check that passes. An
    # operator-supplied VERIFY_PORT is never retried: it names the port whose
    # startup output is being checked.
    if [ "$port_source" = 'probed free port' ] && grep -q 'EADDRINUSE' "$err_file"; then
      if [ "$attempt" -ge "$MAX_BOOT_ATTEMPTS" ]; then
        break
      fi
      taken_port=$port
      if ! port=$(probe_free_port); then
        printf '   FAIL could not determine a free port; set VERIFY_PORT to one\n'
        return 1
      fi
      printf '   ..   port %s was taken between the probe and the bind - retrying on %s (attempt %s of %s)\n' \
        "$taken_port" "$port" "$((attempt + 1))" "$MAX_BOOT_ATTEMPTS"
      continue
    fi
    break
  done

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

  stream_status=0
  stream_scan=$(node -e "$SCAN_PROGRAM" streams "$out_file" "$err_file") || stream_status=$?
  if [ -n "$stream_scan" ]; then printf '%s\n' "$stream_scan"; fi

  if [ "$stream_status" -eq 2 ]; then
    failures=1
    printf '   FAIL the disclosure scan refused to run - it was given no secret name, so it compared nothing\n'
  elif ! scan_covered_every_secret_name "$stream_scan"; then
    failures=1
  elif grep -qE '^   no supplied value rendering found in [0-9]+ stream file\(s\)$' <<<"$stream_scan"; then
    if [ "$stream_status" -eq 0 ]; then
      printf '   ok   no supplied value rendering in either stream\n'
    else
      failures=1
      printf '   FAIL the scan could not read every stream file it was given\n'
    fi
  elif [ "$stream_status" -ne 0 ]; then
    failures=1
    printf '   FAIL a supplied value rendering appears in the server output\n'
  else
    failures=1
    printf '   FAIL the disclosure scan produced no verdict\n'
  fi

  return "$failures"
}

check_disclosure_scan() {
  printf '\n== 3. Disclosure scan over tracked files\n'

  local scan_output scan_status
  scan_status=0
  scan_output=$(node -e "$SCAN_PROGRAM" tracked) || scan_status=$?
  if [ -n "$scan_output" ]; then printf '%s\n' "$scan_output"; fi

  if [ "$scan_status" -eq 2 ]; then
    printf '   FAIL the disclosure scan refused to run - it was given no secret name, so it compared nothing\n'
    return 1
  fi
  scan_covered_every_secret_name "$scan_output" || return 1

  if grep -qE '^   no supplied value found in [0-9]+ tracked files$' <<<"$scan_output"; then
    if [ "$scan_status" -eq 0 ]; then
      return 0
    fi
    printf '   FAIL the scan could not read every tracked file it found\n'
    return 1
  fi
  if [ "$scan_status" -ne 0 ] && [ -n "$scan_output" ]; then
    # The scan program printed its own FAILED verdict or clear diagnostic.
    return 1
  fi
  printf '   FAIL the disclosure scan produced no verdict\n'
  return 1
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
