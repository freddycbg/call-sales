#!/bin/sh
# Runs the database tests on a throwaway local Postgres 16. Needs root (it uses the postgres user).
set -e
cd "$(dirname "$0")/.."; P=/usr/lib/postgresql/16/bin; T=$(mktemp -d); chown postgres "$T"
su postgres -c "$P/initdb -D $T/data -A trust >/dev/null && $P/pg_ctl -D $T/data -o '-k $T -c listen_addresses=' -l $T/log -w start >/dev/null"
trap 'su postgres -c "$P/pg_ctl -D $T/data -m fast stop >/dev/null"' EXIT
q="psql -h $T -U postgres -q -v ON_ERROR_STOP=1"
$q < tests/stub.sql; cat migrations/*.sql | $q
$q -At < tests/crm.sql 2>&1 | grep -E 'PASS|FAIL|ERROR' | sed 's/.*NOTICE: *//'
