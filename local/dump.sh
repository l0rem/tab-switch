#!/usr/bin/env bash
# Write tab-switch's current window list to its test log (see testLogPath in AGENTS.md).
exec swift -e 'import Foundation; DistributedNotificationCenter.default().postNotificationName(.init("local.tabswitch.dump"), object: nil, userInfo: nil, deliverImmediately: true)'
