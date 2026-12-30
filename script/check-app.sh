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
# TEY_GENERATE_FLAGS is passed on to `tey generate`: --unconfined where Tey has no
# sandbox to run a plugin in, which is everywhere but macOS.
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

fail() { echo "check-app: $1" >&2; [ ! -f "$work/server.log" ] || cat "$work/server.log" >&2; exit 1; }

# `tey generate metro:app` in a folder `tey init` made writes the same
# application as `tey new-app`, whatever that folder held.
mkdir -p "$work/generated/chat"
(
  cd "$work/generated/chat"
  tey init < /dev/null
  sed '$d' package.kex > package.kex.new
  printf '  tey("metro", path: "%s")\nend\n' "$metro" >> package.kex.new
  mv package.kex.new package.kex
  tey install --approve-plugins
  tey generate metro:app --force ${TEY_GENERATE_FLAGS:-}
) > "$work/out" 2>&1 || { cat "$work/out" >&2; fail "tey generate metro:app failed"; }
for folder in app config db public spec src; do
  diff -r "$app/$folder" "$work/generated/chat/$folder" >&2 || fail "tey generate metro:app and tey new-app differ in $folder/"
done

tey odbc
tey test
if [ -n "${CHECK_BROWSER:-}" ]; then tey test:browser; fi

# The next migration: generated, given a column, run, undone and run again.
tey generate harmat:migration --name add_nickname --force ${TEY_GENERATE_FLAGS:-}
migration=db/migrate/N0003_add_nickname.kex
grep -q "N0003AddNickname.change" db/migrations.kex || fail "the generated migration is not in db/migrations.kex"
column='t.text(:nickname, default: "")'
sed "s/^  # addColumn.*/  addColumn(:users) do |t| $column end/" "$migration" > "$work/new" && cp "$work/new" "$migration"
sed "s/^  t.text(:password_hash)/&\\
  $column/" db/schema/users.kex > "$work/new" && cp "$work/new" db/schema/users.kex
driver="${SQLITE_DRIVER:-/opt/homebrew/lib/libsqlite3odbc.dylib}"
export DATABASE_DSN="Driver=$driver;Database=$work/migrations.sqlite3"
tey db:migrate > "$work/out"; grep -q "migrated add_nickname" "$work/out" || { cat "$work/out" >&2; fail "db:migrate did not run the generated migration"; }
tey db:rollback > "$work/out"; grep -q "rolled back add_nickname" "$work/out" || { cat "$work/out" >&2; fail "db:rollback did not undo the generated migration"; }
tey db:migrate > "$work/out"; grep -q "migrated add_nickname" "$work/out" || { cat "$work/out" >&2; fail "db:migrate did not run the migration again"; }
unset DATABASE_DSN
# The application's own spec still holds with one more migration.
tey test spec/app.spec.kex

# Signing up in a server just started, as the first person to open the new
# application does. The application's specs cannot stand in for this: they
# have used its models by then, and a type nothing has used yet is where a
# query went wrong (kexhq/kex#1696).
port="${CHECK_PORT:-4390}"
base="http://127.0.0.1:$port"
log="$work/server.log"

DATABASE_DSN="Driver=$driver;Database=$work/signup.sqlite3" \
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
