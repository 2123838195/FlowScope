#!/bin/bash
# Build a current-user-only macOS Installer product. No signing credentials needed
# for a local build. The resulting pkg is unsigned and has not been notarized.
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in
  '') bash build.sh ;;
  --from-build) ;;
  *) echo 'Usage: bash Tools/Package.sh [--from-build]' >&2; exit 64 ;;
esac
app="$PWD/build/流量簿.app"
swap="$PWD/build/FlowSwap"
plist="$app/Contents/Info.plist"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$plist")" = local.flowscope.mac
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
codesign --verify --deep --strict "$app"
for file in FlowScope FlowWatch FlowReader; do
  /usr/bin/lipo "$app/Contents/MacOS/$file" -verify_arch arm64
  codesign --verify --strict "$app/Contents/MacOS/$file"
done
codesign --verify --strict "$swap"
/usr/bin/lipo "$swap" -verify_arch arm64
stage="$(mktemp -d "$PWD/build/pkg.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
s="$stage/Scripts"
mkdir "$s" "$stage/Resources"
# Never include a whole local build or home directory in the distribution.
ditto --norsrc "$app" "$s/流量簿.app"
cp -X "$swap" Tools/{Update,Stop,Resume,Restore}.sh LICENSE "$s/"
chmod 755 "$s/FlowSwap" "$s"/*.sh
diff -qr "$app" "$s/流量簿.app"
codesign --verify --deep --strict "$s/流量簿.app"

cat > "$s/postinstall" <<'POST'
#!/bin/bash
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 077
cd "$(dirname "$0")"
uid="$(id -u)"
# A user-domain install is unprivileged. Never provision a different account.
if [[ "$uid" == 0 || -z "${HOME:-}" || "$HOME" == / || ! "$HOME" -ef "$2" ]]; then
  echo '请在登录的 Mac 用户下安装流量簿。' >&2
  exit 1
fi
domain="gui/$uid"
label=local.flowscope.reader
app="$HOME/Applications/流量簿.app"
agent="$HOME/Library/LaunchAgents/$label.plist"
data="$HOME/Library/Application Support/FlowScope"
tools="$data/管理工具"
src="$PWD/流量簿.app"
job="$domain/$label"
test ! -L "$app" && test ! -L "$agent" && test ! -L "$data" && test ! -L "$tools" || exit 1
codesign --verify --deep --strict "$src"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$src/Contents/Info.plist")" = local.flowscope.mac
for f in FlowScope FlowWatch FlowReader;do test -x "$src/Contents/MacOS/$f";done
mkdir -p "$HOME/Applications" "$HOME/Library/LaunchAgents" "$tools"
scratch="$(mktemp -d "$HOME/Applications/.flowscope.XXXXXXXX")"
trap 'rm -rf "$scratch"' EXIT

# Preserve an intentional pause across upgrades and repair a missing registration.
paused=0
if [[ -e "$agent" ]]; then
  plutil -lint "$agent"
  test "$(plutil -extract Label raw "$agent")" = "$label"
  test "$(plutil -extract ProgramArguments.0 raw "$agent")" = "$app/Contents/MacOS/FlowWatch"
  test "$(plutil -extract ProgramArguments.1 raw "$agent")" = "$app/Contents/MacOS/FlowReader"
else
  for backup in "$data"/reader.disabled-*.plist;do
    if [[ -f "$backup" ]];then paused=1;break;fi
  done
  if [[ $paused == 0 ]];then
    reg="$scratch/$label.plist"
    plutil -create xml1 "$reg"
    plutil -insert Label -string "$label" "$reg"
    plutil -insert ProgramArguments -array "$reg"
    plutil -insert ProgramArguments.0 -string "$app/Contents/MacOS/FlowWatch" "$reg"
    plutil -insert ProgramArguments.1 -string "$app/Contents/MacOS/FlowReader" "$reg"
    plutil -insert RunAtLoad -bool YES "$reg"
    plutil -insert KeepAlive -dictionary "$reg"
    plutil -insert KeepAlive.SuccessfulExit -bool NO "$reg"
    plutil -insert WatchPaths -array "$reg"
    plutil -insert WatchPaths.0 -string /tmp/verge "$reg"
    plutil -insert WatchPaths.1 -string /tmp/verge/verge-mihomo.sock "$reg"
    plutil -insert StartInterval -integer 60 "$reg"
    plutil -insert ThrottleInterval -integer 4 "$reg"
    plutil -insert ProcessType -string Background "$reg"
    plutil -insert ExitTimeOut -integer 5 "$reg"
    plutil -insert StandardOutPath -string /dev/null "$reg"
    plutil -insert StandardErrorPath -string /dev/null "$reg"
    chmod 600 "$reg"
    plutil -lint "$reg"
  fi
fi

if [[ -e "$app" ]];then
  # Reuse the verified SQLite backup, downgrade guard and atomic swap.
  /bin/bash ./Update.sh
else
  ditto "$src" "$scratch/new.app"
  codesign --verify --deep --strict "$scratch/new.app"
  diff -qr "$src" "$scratch/new.app"
  mv "$scratch/new.app" "$app"
fi
codesign --verify --deep --strict "$app"
for pair in 'Stop.sh:暂停采集.command' 'Resume.sh:恢复采集.command' 'Restore.sh:恢复备份.command' 'LICENSE:LICENSE'; do
  file="${pair#*:}"
  cp "${pair%%:*}" "$scratch/$file"
  if [[ "$file" == *.command ]];then chmod 700 "$scratch/$file";fi
  mv -f "$scratch/$file" "$tools/$file"
done
if [[ $paused == 1 ]];then
  echo '已保留之前的暂停设置。'
  exit 0
fi
if [[ ! -e "$agent" ]];then mv "$reg" "$agent";fi
if ! launchctl print "$job" >/dev/null 2>&1;then
  launchctl bootstrap "$domain" "$agent" || launchctl print "$job" >/dev/null
fi
launchctl print "$job" >/dev/null
echo '流量簿已安装，用户级自动采集已注册。'
POST
chmod 755 "$s/postinstall"
bash -n "$s/postinstall"

cat > "$stage/Resources/welcome.html" <<EOF
<!doctype html><html lang="zh-CN"><meta charset="utf-8">
<style>body{font:13px -apple-system,sans-serif;line-height:1.55;margin:4px 12px}h2{font-size:19px}b{font-weight:600}</style>
<h2>流量簿 $version</h2>
<p>查看这台 Mac 上每个订阅和节点的历史用量，核对共享套餐。</p>
<p><b>安装范围</b>　仅安装给当前用户。需要 Apple 芯片、macOS 14 或更新版本，以及使用默认配置的 Clash Verge Rev。</p>
<p><b>后台采集</b>　首次安装将注册登录启动项，随内核采集。关闭统计窗口或退出面板后仍会继续记录。用量保存在本机。</p>
<p><b>如果已安装</b>　请先按 ⌘Q 退出流量簿面板。更新会保留历史记录和暂停状态，无需退出 Clash。</p>
</html>
EOF
cat > "$stage/Resources/done.html" <<'EOF'
<!doctype html><html lang="zh-CN"><meta charset="utf-8">
<style>body{font:13px -apple-system,sans-serif;line-height:1.55;margin:4px 12px}h2{font-size:19px}</style>
<h2>流量簿已安装</h2>
<p>在聚焦搜索中输入「流量簿」打开面板，或在个人文件夹的「应用程序」中找到它。</p>
<p>启动 Clash Verge Rev 后，进入「采集状态」确认连接。首次运行从当前用量开始记录。之前手动暂停的用户仍会保持暂停。</p>
<p>需要暂停或恢复时，可从流量簿右上角的导出菜单打开数据目录，进入「管理工具」。</p>
</html>
EOF
cat > "$stage/Distribution.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>流量簿 $version</title>
  <options customize="never" require-scripts="false" hostArchitectures="arm64"/>
  <domains enable_anywhere="false" enable_currentUserHome="true" enable_localSystem="false"/>
  <volume-check><allowed-os-versions><os-version min="14.0"/></allowed-os-versions></volume-check>
  <welcome file="welcome.html" mime-type="text/html"/>
  <conclusion file="done.html" mime-type="text/html"/>
  <choices-outline><line choice="main"/></choices-outline>
  <choice id="main" title="流量簿" visible="false"><pkg-ref id="local.flowscope.mac.user"/></choice>
  <pkg-ref id="local.flowscope.mac.user" version="$version" onConclusion="none">FlowScope.pkg</pkg-ref>
</installer-gui-script>
EOF
pkgbuild --identifier local.flowscope.mac.user --version "$version" --nopayload \
  --scripts "$s" "$stage/FlowScope.pkg"
name="FlowScope-$version-macOS-arm64.pkg"
productbuild --distribution "$stage/Distribution.xml" --package-path "$stage" \
  --resources "$stage/Resources" "$stage/$name"
mv "$stage/$name" "build/$name"
(cd build; shasum -a 256 "$name" | tee "$name.sha256")
