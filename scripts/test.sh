#!/bin/bash
# Runs every unit test and prints only the results. The full log is in .build/test.log.
cd "$(dirname "$0")/.." || exit 1
mkdir -p .build
swift test > .build/test.log 2>&1
status=$?
grep -E "error:|✘|PERF|Test run with|Issue recorded" .build/test.log | sort -u | head -60
exit $status
