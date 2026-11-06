#!/bin/bash
# Local-only collector probe. No config, Keychain, networking, navigation or title logging.
set -euo pipefail
cd "$(dirname "$0")/.."
usage() {
  printf '%s\n' 'Usage: bash scripts/probe-bilibili.sh --allow-video-title [--allow-video-cover]' 'Explicitly permits reading the foreground Safari/Chrome Bilibili video title and, only with the second flag, its public cover for this probe only.' >&2
}
allow_title=false
allow_cover=false
for argument in "$@"; do
  case "$argument" in
    --allow-video-title) allow_title=true ;;
    --allow-video-cover) allow_cover=true ;;
    *) usage; exit 2 ;;
  esac
done
if [[ "$allow_title" != true ]]; then usage; exit 2; fi
build="$PWD/.build/local-probe"
mkdir -p "$build"
swiftc -swift-version 5 -emit-library -emit-module -module-name NowcastCore Sources/NowcastCore/*.swift -emit-module-path "$build/NowcastCore.swiftmodule" -o "$build/libNowcastCore.dylib"
python3 - "$build/Probe.swift" "$allow_cover" <<'PY'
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
    config.collectBilibiliCover = __ALLOW_COVER__
    let sample = await Collector().sample(bundleID: bundle, config: config, musicRunning: false, readActivity: true, readMusic: false)
    print("collector activity kind: \\(sample.activity?.kind ?? "none")")
    print("video title present: \\(sample.activity?.kind == "video")")
    print("video cover present: \\(sample.activity?.image != nil)")
    print("warning: \\(sample.warning ?? "none")")
  }
}
'''.replace('__ALLOW_COVER__', sys.argv[2]))
PY
swiftc -swift-version 5 -parse-as-library -I "$build" -L "$build" -lNowcastCore -Xlinker -rpath -Xlinker "$build" Sources/Nowcast/Collector.swift "$build/Probe.swift" -o "$build/CollectorProbe"
# Delay lets the operator foreground a browser without sending UI events.
printf '%s\n' 'Switch to Safari/Chrome within 5 seconds. Probe never prints the title or URL.'
sleep 5
"$build/CollectorProbe"
