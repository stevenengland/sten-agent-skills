#!/usr/bin/env bash
# pr-threads.test.sh on a host that refuses GraphQL, as a Claude Code cloud session does.
#
# Run:  bash plugins/stenswf/tests/pr-threads-no-graphql.test.sh
HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
FAKE_NO_GRAPHQL=1 exec bash "$HERE/pr-threads.test.sh"
