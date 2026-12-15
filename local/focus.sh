#!/usr/bin/env bash
# Focus window <CGWindowID> through tab-switch, as if picked in the switcher (tests).
exec swift -e "import Foundation; DistributedNotificationCenter.default().postNotificationName(.init(\"local.tabswitch.focus\"), object: \"$1\", userInfo: nil, deliverImmediately: true)"
