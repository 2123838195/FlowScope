#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")"
src="$PWD/../build/流量簿.app"
if [[ -d "$PWD/流量簿.app" ]]; then src="$PWD/流量簿.app";fi
app="$HOME/Applications/流量簿.app"
agent="$HOME/Library/LaunchAgents/local.flowscope.reader.plist"
domain="gui/$(id -u)"
if [[ -e "$app" || -e "$agent" ]];then
  echo '已存在流量簿或其后台服务。为保护现有安装，未覆盖。'
  exit 1
fi
codesign --verify --deep --strict "$src"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$src/Contents/Info.plist")" = 'local.flowscope.mac'
mkdir -p "$HOME/Applications" "$HOME/Library/LaunchAgents"
ditto "$src" "$app"
codesign --verify --deep --strict "$app"
cat > "$agent" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
 <key>Label</key><string>local.flowscope.reader</string>
 <key>ProgramArguments</key>
 <array>
   <string>$app/Contents/MacOS/FlowWatch</string>
   <string>$app/Contents/MacOS/FlowReader</string>
 </array>
 <key>RunAtLoad</key><true/>
 <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
 <key>WatchPaths</key><array><string>/tmp/verge</string><string>/tmp/verge/verge-mihomo.sock</string></array>
 <key>StartInterval</key><integer>60</integer>
 <key>ThrottleInterval</key><integer>4</integer>
 <key>ProcessType</key><string>Background</string>
 <key>ExitTimeOut</key><integer>5</integer>
 <key>StandardOutPath</key><string>/dev/null</string>
 <key>StandardErrorPath</key><string>/dev/null</string>
</dict>
</plist>
PLIST
plutil -lint "$agent"
launchctl bootstrap "$domain" "$agent"
echo '已安装到当前用户的应用程序目录，后台采集已启用。'
