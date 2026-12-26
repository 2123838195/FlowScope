#!/bin/bash
set -eu
agent="$HOME/Library/LaunchAgents/local.flowscope.reader.plist"
if [[ ! -f "$agent" ]];then
  src="$(find "$HOME/Library/Application Support/FlowScope" -maxdepth 1 -name 'reader.disabled-*.plist' | sort | tail -1)"
  test -f "$src"
  mv "$src" "$agent"
fi
if ! launchctl print "gui/$(id -u)/local.flowscope.reader" >/dev/null 2>&1;then
  launchctl bootstrap "gui/$(id -u)" "$agent"
fi
echo '自动采集已启用。'
