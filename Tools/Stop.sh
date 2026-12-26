#!/bin/bash
set -eu
agent="$HOME/Library/LaunchAgents/local.flowscope.reader.plist"
if [[ -f "$agent" ]];then
  mkdir -p "$HOME/Library/Application Support/FlowScope"
  if launchctl print "gui/$(id -u)/local.flowscope.reader" >/dev/null 2>&1;then
    launchctl bootout "gui/$(id -u)" "$agent"
  fi
  mv "$agent" "$HOME/Library/Application Support/FlowScope/reader.disabled-$(date +%s).plist"
fi
echo '自动采集已关闭。流量簿和本地数据都已保留。'
