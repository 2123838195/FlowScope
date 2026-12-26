#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")"
src="$PWD/../build/流量簿.app"
swap="$PWD/../build/FlowSwap"
if [[ -d "$PWD/流量簿.app" ]];then src="$PWD/流量簿.app";swap="$PWD/FlowSwap";fi
app="$HOME/Applications/流量簿.app"
data="$HOME/Library/Application Support/FlowScope"
db="$data/FlowScope.sqlite"
agent="$HOME/Library/LaunchAgents/local.flowscope.reader.plist"
domain="gui/$(id -u)"
job="$domain/local.flowscope.reader"
for package in "$src" "$app";do
  test -d "$package" && test ! -L "$package" || exit 1
  codesign --verify --deep --strict "$package"
  test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$package/Contents/Info.plist")" = 'local.flowscope.mac'
done
codesign --verify --strict "$swap"
if [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Contents/Info.plist")" -gt "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$src/Contents/Info.plist")" ]];then
  echo '已安装更高版本，未执行降级。';exit 1
fi
if diff -qr "$src" "$app" >/dev/null; then echo '已是此版本。';exit 0;fi
if [[ -n "$(lsappinfo find bundleID=local.flowscope.mac 2>/dev/null || true)" ]];then
  echo '请先按 ⌘Q 退出流量簿面板。后台可以保持运行。';exit 2
fi
restart=0
for binary in FlowReader FlowWatch;do
  if ! cmp -s "$app/Contents/MacOS/$binary" "$src/Contents/MacOS/$binary";then restart=1;fi
done
if [[ "$restart" == 1 ]] && ! launchctl print "$job" >/dev/null 2>&1; then restart=0;fi
mkdir -p "$data"
dir="$(mktemp -d "$data/Revision.XXXXXX")"
stage="$dir/upgrade.noindex"
mkdir "$stage"
echo "备份目录 $dir"
ditto -c -k --keepParent "$app" "$dir/previous.zip"
ditto -x -k "$dir/previous.zip" "$stage"
diff -qr "$app" "$stage/流量簿.app"
codesign --verify --deep --strict "$stage/流量簿.app"
ditto "$src" "$stage/new.app"
codesign --verify --deep --strict "$stage/new.app"
diff -qr "$src" "$stage/new.app"
if [[ -f "$db" ]];then
  (cd "$dir"; sqlite3 -readonly -cmd '.timeout 4000' "$db" ".backup before.sqlite")
  test "$(sqlite3 -readonly "file:$dir/before.sqlite?immutable=1" 'pragma integrity_check;')" == 'ok'
  test "$(sqlite3 -readonly "file:$dir/before.sqlite?immutable=1" 'pragma user_version;')" == '1'
fi
paused=0
changed=0
rollback() {
  if [[ $changed == 1 ]];then "$swap" "$stage/new.app" "$app";fi
  if [[ $paused == 1 ]];then launchctl bootstrap "$domain" "$agent";fi
}
trap rollback EXIT
if [[ $restart == 1 ]];then
  launchctl bootout "$domain" "$agent"
  paused=1
fi
"$swap" "$stage/new.app" "$app"
changed=1
diff -qr "$src" "$app"
diff -qr "$stage/new.app" "$stage/流量簿.app"
codesign --verify --deep --strict "$app"
if [[ $paused == 1 ]];then
  launchctl bootstrap "$domain" "$agent"
  paused=0
else
  echo '后台服务及启停设置保持原状。'
fi
changed=0
trap - EXIT
# Only the two verified copies of the previous app in our private staging directory.
rm -r "$stage/new.app" "$stage/流量簿.app"
rmdir "$stage"
echo '已更新应用，旧版已压缩，原数据库未替换。'
