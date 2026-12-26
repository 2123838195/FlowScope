#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=14.0
out="$PWD/build"
app="$out/流量簿.app/Contents"
bin="$app/MacOS"
mkdir -p "$bin" "$app/Resources" "$out/obj" "$out/cache"
for c in Vendor/yaml/*.c Sources/Bridge.c; do
  obj="$out/obj/$(basename "$c").o"
  if [[ "$c" -nt "$obj" || Sources/Bridge.h -nt "$obj" ]];then
    clang -O2 -I Vendor/yaml -DYAML_VERSION_STRING='"0.2.7"' -DYAML_VERSION_MAJOR=0 -DYAML_VERSION_MINOR=2 -DYAML_VERSION_PATCH=7 -c "$c" -o "$obj"
  fi
done

opts=(-target arm64-apple-macos14.0 -swift-version 5 -O -module-cache-path "$out/cache" -parse-as-library)
core=(Sources/Shared.swift Sources/Catalog.swift Sources/Accounting.swift -import-objc-header Sources/Bridge.h "$out"/obj/*.o -lbsm -lcurl -lsqlite3)
if [[ "${1:-}" == "test" ]]; then
  swiftc "${opts[@]}" "${core[@]}" Tests/Tests.swift -o "$out/tests"
  "$out/tests"
  exit
fi
if [[ "${1:-}" == "stress" ]];then
  swiftc "${opts[@]}" "${core[@]}" Tests/Stress.swift -o "$out/stress"
  "$out/stress"
  exit
fi
if [[ "${1:-}" != "ui" ]]; then
  clang -O2 Sources/Supervisor.c -o "$bin/FlowWatch"
  swiftc "${opts[@]}" "${core[@]}" Sources/Worker.swift -o "$bin/FlowReader"
fi
if [[ "${1:-}" == "worker" ]];then exit;fi
swiftc "${opts[@]}" Sources/Shared.swift Sources/Report.swift Sources/Selection.swift Sources/Quota.swift Sources/Dashboard.swift Sources/CalendarView.swift Sources/PlanView.swift Sources/Appearance.swift Sources/Motion.swift Sources/PlotSeries.swift -lsqlite3 -o "$bin/FlowScope"
clang -O2 Tools/Swap.c -o "$out/FlowSwap"
codesign --force --sign - "$out/FlowSwap"
cp Resources/Info.plist "$app/"
cp Resources/Return*.png Resources/AppIcon.icns Vendor/yaml/License "$app/Resources/"
if [[ "${1:-}" != "ui" ]]; then
  codesign --force --sign - "$bin/FlowWatch"
  codesign --force --sign - "$bin/FlowReader"
fi
codesign --force --sign - "$app/.."
codesign --verify --deep --strict "$app/.."
