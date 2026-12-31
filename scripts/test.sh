#!/bin/bash
# Runs every unit test. The slow image reading tests run beside the rest, not after them.
# Prints only the results. Full logs are in .build/test-*.log.
cd "$(dirname "$0")/.." || exit 1
mkdir -p .build
swift build --build-tests > .build/test-build.log 2>&1 || { grep -E "error:" .build/test-build.log | sort -u | head -40; exit 1; }
swift test --skip-build --skip readsWordsInsideAnImage > .build/test-main.log 2>&1 & main=$!
swift test --skip-build --filter readsWordsInsideAnImage > .build/test-image.log 2>&1 & image=$!
status=0
wait $main || status=1
wait $image || status=1
grep -hE "error:|✘|PERF|Test run with|Issue recorded" .build/test-main.log .build/test-image.log | sort -u | head -60
exit $status
