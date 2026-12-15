#!/usr/bin/env bash
# Open the switcher for 2 s without pressing Cmd-Tab (for screenshots/tests).
exec swift -e 'import Foundation; DistributedNotificationCenter.default().postNotificationName(.init("local.tabswitch.peek"), object: nil, userInfo: nil, deliverImmediately: true)'
