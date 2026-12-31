#!/bin/bash
# Tells the running demo app to do something: full, compact, close, welcome, delete-all, settings 0 to 4.
exec /usr/bin/osascript -l JavaScript -e 'function run(words) {
    ObjC.import("Foundation")
    $.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately("CopyAttic.demo", words.join(" "), $(), true)
    // Leaving straight away would drop the message.
    $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(0.2))
}' "$@" >/dev/null
