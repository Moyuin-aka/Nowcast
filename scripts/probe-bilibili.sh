#!/bin/bash
# Local-only collector probe. No config, Keychain, networking, navigation or title logging.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "${1:-}" == --allow-video-title ]] || {
  printf '%s\n' 'Usage: bash scripts/probe-bilibili.sh --allow-video-title' 'Explicitly permits reading the foreground Safari/Chrome Bilibili video title for this probe only.' >&2
  exit 2
}
build="$PWD/.build/local-probe"
mkdir -p "$build"
swiftc -swift-version 5 -emit-library -emit-module -module-name NowcastCore Sources/NowcastCore/*.swift -emit-module-path "$build/NowcastCore.swiftmodule" -o "$build/libNowcastCore.dylib"
python3 - "$build/Probe.swift" <<'PY'
from pathlib import Path
import sys
Path(sys.argv[1]).write_text('''import AppKit
import NowcastCore
@main struct Probe {
  static func main() async {
    let bundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
    guard ["com.apple.Safari", "com.google.Chrome"].contains(bundle) else {
      print("BLOCKED: Safari or Chrome is not the foreground application. No browser queried.")
      return
    }
    var config = Configuration(); config.collectBilibiliTitle = true
    let sample = await Collector().sample(bundleID: bundle, config: config, musicRunning: false, readActivity: true, readMusic: false)
    print("collector activity kind: \\(sample.activity?.kind ?? "none")")
    print("video title present: \\(sample.activity?.kind == "video")")
    print("warning: \\(sample.warning ?? "none")")
  }
}
''')
PY
swiftc -swift-version 5 -parse-as-library -I "$build" -L "$build" -lNowcastCore -Xlinker -rpath -Xlinker "$build" Sources/Nowcast/Collector.swift "$build/Probe.swift" -o "$build/CollectorProbe"
# Delay lets the operator foreground a browser without sending UI events.
printf '%s\n' 'Switch to Safari/Chrome within 5 seconds. Probe never prints the title or URL.'
sleep 5
"$build/CollectorProbe"
