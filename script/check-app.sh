#!/bin/sh
# Whether an application generated from this checkout works: it is generated
# into a temporary directory, installed with this Metro, and its specs run.
# One of them opens `tey console` and queries its database.
#
#   sh script/check-app.sh
#
# Needs what an application needs: a SQLite ODBC driver (SQLITE_DRIVER names
# it when it is not where Homebrew puts it), and on an Erlang without its ODBC
# port program, a C compiler and the unixODBC headers to build one.
set -eu

metro=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/metro-app.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
app="$work/chat"

cd "$metro"
tey new-app "$app"

cd "$app"
sed "s|tey(\"metro\", .*|tey(\"metro\", path: \"$metro\")|" package.kex > package.kex.new
mv package.kex.new package.kex
grep -q "path: \"$metro\"" package.kex || { echo "check-app: package.kex does not name Metro" >&2; exit 1; }

tey install --approve-plugins
tey odbc
tey test
if [ -n "${CHECK_BROWSER:-}" ]; then tey test:browser; fi

# Signing up in a server just started, as the first person to open the new
# application does. The application's specs cannot stand in for this: they
# have used its models by then, and a type nothing has used yet is where a
# query went wrong (kexhq/kex#1696).
port="${CHECK_PORT:-4390}"
base="http://127.0.0.1:$port"
log="$work/server.log"
fail() { echo "check-app: $1" >&2; cat "$log" >&2; exit 1; }

DATABASE_DSN="Driver=${SQLITE_DRIVER:-/opt/homebrew/lib/libsqlite3odbc.dylib};Database=$work/signup.sqlite3" \
  PORT="$port" tey server > "$log" 2>&1 < /dev/null &
server=$!
trap 'kill "$server" 2>/dev/null || true; wait "$server" 2>/dev/null || true; rm -rf "$work"' EXIT HUP INT TERM

tries=0
until curl -fs -o /dev/null "$base/signin"; do
  kill -0 "$server" 2>/dev/null || fail "the server stopped before it was ready"
  tries=$((tries + 1))
  [ "$tries" -lt 60 ] || fail "the server was never ready"
  sleep 1
done

curl -s "$base/" | grep -q "Erlang/OTP" || fail "the welcome page does not show the versions"

status=$(curl -s -c "$work/cookies" -o "$work/page.html" -w '%{http_code}' -H "Origin: $base" \
  --data-urlencode "email=ada@example.com" --data-urlencode "password=correct horse battery" "$base/register")
[ "$status" = 303 ] || { cat "$work/page.html" >&2; fail "signing up returned $status, not 303"; }
curl -s -b "$work/cookies" "$base/home" | grep -q "ada@example.com" || fail "the home page does not know who signed up"

# What goes wrong is said on the page, and in the log.
status=$(curl -s -o "$work/page.html" -w '%{http_code}' -H "Origin: $base" \
  --data-urlencode "email=ada@example.com" --data-urlencode "password=not the password" "$base/signin")
[ "$status" = 422 ] || fail "a wrong password returned $status, not 422"
grep -q "do not match an account" "$work/page.html" || fail "the page does not say the password was wrong"
grep -q "POST /signin.*422" "$log" || fail "the log does not say a sign-in was refused"
echo "check-app: signed up in a new application"
