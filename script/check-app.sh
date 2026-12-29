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

sh script/setup-odbc.sh db/odbc
tey install --approve-plugins
tey test
