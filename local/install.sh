#!/usr/bin/env bash
# Build, sign with the Apple Development cert (keeps Accessibility and Screen
# Recording grants across rebuilds), install to /Applications, restart.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/make-app.sh release
codesign --force --options runtime --sign "Apple Development" tab-switch.app
rm -rf /Applications/tab-switch.app
cp -R tab-switch.app /Applications/
PLIST=~/Library/LaunchAgents/local.tabswitch.plist
if [ ! -f "$PLIST" ]; then
  cat > "$PLIST" <<'PL'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>local.tabswitch</string>
  <key>ProgramArguments</key><array><string>/Applications/tab-switch.app/Contents/MacOS/tab-switch</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ProcessType</key><string>Interactive</string>
</dict>
</plist>
PL
  launchctl bootstrap "gui/$(id -u)" "$PLIST"
else
  launchctl kickstart -k "gui/$(id -u)/local.tabswitch"
fi
echo "installed /Applications/tab-switch.app"
