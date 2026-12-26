#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")"
data="$HOME/Library/Application Support/FlowScope"
agent="$HOME/Library/LaunchAgents/local.flowscope.reader.plist"
db="$data/FlowScope.sqlite"
if [[ $# -lt 1 ]];then
  echo '请将从流量簿导出的 SQLite 备份文件拖入此处，按回车确认路径。'
  IFS= read -r src
  src="${src% }"
  src="${src//\\ / }"
else
  src="$1"
fi
test -f "$src" || { echo '没有找到文件。';exit 1; }
if [[ -s "$src-wal" ]];then
  echo '请选择从面板导出的独立备份，不能直接恢复运行中的数据库。';exit 1
fi
# A standalone SQLite backup may still carry the WAL journal flag.
src="${src//%/%25}"
src="${src//\?/%3F}"
src="${src//#/%23}"
src="file:$src?immutable=1"
test "$(sqlite3 -readonly "$src" 'PRAGMA quick_check;PRAGMA user_version;')" = $'ok\n1' || { echo '备份格式不匹配。';exit 1; }
test "$(sqlite3 -readonly "$src" "select count(*) from sqlite_master where type='table' and name in ('meta','usage','subs','quota','events','nodeinfo');")" = 6
test "$(sqlite3 -readonly "$src" "select count(*) from meta where key='checkpoint' and json_valid(value);")" = 1
echo '请先退出流量簿的统计窗口。恢复会用备份替换当前记录，原文件将另存。输入 RESTORE 继续。'
IFS= read -r reply
[[ "$reply" == RESTORE ]] || exit 0
mkdir -p "$data"
dir=$(mktemp -d "$data/Restore.XXXXXX")
sqlite3 -readonly "$src" ".backup '$dir/verified.sqlite'"
test "$(sqlite3 -readonly "file:$dir/verified.sqlite?immutable=1" 'PRAGMA quick_check;')" = ok
running=0
if launchctl print "gui/$(id -u)/local.flowscope.reader" >/dev/null 2>&1;then
  running=1
  launchctl bootout "gui/$(id -u)" "$agent"
  sleep 2
fi
if pgrep -u "$(id -u)" -x FlowReader >/dev/null;then
  echo '采集器仍在运行，没有替换记录。'
  if [[ $running == 1 ]];then launchctl bootstrap "gui/$(id -u)" "$agent";fi
  exit 1
fi
for f in "$db" "$db-shm" "$db-wal";do
  if [[ -f "$f" ]];then mv "$f" "$dir/";fi
done
mv "$dir/verified.sqlite" "$db"
if [[ $running == 1 ]];then launchctl bootstrap "gui/$(id -u)" "$agent";fi
echo "已恢复，旧数据保存在 $dir"
