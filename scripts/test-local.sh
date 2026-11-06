#!/bin/bash
# Run new Swift Testing tests when local CLT lacks XCTest / has broken ManifestAPI.
set -euo pipefail
cd "$(dirname "$0")/.."
build="$PWD/.build/local-tests"
frameworks="$(xcode-select -p)/Library/Developer/Frameworks"
mkdir -p "$build"
swiftc -swift-version 5 -enable-testing -emit-library -emit-module -module-name NowcastCore Sources/NowcastCore/*.swift -emit-module-path "$build/NowcastCore.swiftmodule" -o "$build/libNowcastCore.dylib"
python3 - "$build/Runner.swift" <<'PY'
import pathlib, sys
pathlib.Path(sys.argv[1]).write_text('import Testing\nimport Darwin\n@main struct Runner { static func main() async { let code: CInt = await Testing.__swiftPMEntryPoint(); exit(code) } }\n')
# Run the unchanged XCTest test bodies with native Swift Testing assertions.
# This adapter is only needed because this CLT installation has no XCTest.
original=pathlib.Path('Tests/NowcastCoreTests/PresenceTests.swift').read_text()
original=original.replace('import XCTest', 'import Testing\nimport Foundation').replace('final class PresenceTests: XCTestCase', 'struct LegacyPresenceTests').replace('  func test', '  @Test func test')
original += '''
private func XCTAssertEqual<T: Equatable>(_ a: T, _ b: T) { #expect(a == b) }
private func XCTAssertTrue(_ value: Bool) { #expect(value) }
private func XCTAssertFalse(_ value: Bool) { #expect(!value) }
private func XCTAssertNil<T>(_ value: T?) { #expect(value == nil) }
private func XCTAssertNotNil<T>(_ value: T?) { #expect(value != nil) }
private func XCTUnwrap<T>(_ value: T?) throws -> T { try #require(value) }
'''
pathlib.Path(sys.argv[1]).with_name('LegacyPresenceTests.swift').write_text(original)
PY
swiftc -D LOCAL_COLLECTOR -swift-version 5 -parse-as-library -plugin-path "$(xcode-select -p)/usr/lib/swift/host/plugins/testing" -F "$frameworks" -I "$build" -L "$build" -lNowcastCore -Xlinker -rpath -Xlinker "$build" -Xlinker -rpath -Xlinker "$frameworks/../usr/lib" -Xlinker -rpath -Xlinker "$frameworks" Sources/Nowcast/Collector.swift Tests/NowcastCoreTests/BilibiliTests.swift Tests/NowcastCollectorTests/*.swift "$build/LegacyPresenceTests.swift" "$build/Runner.swift" -o "$build/NowcastLocalTests"
"$build/NowcastLocalTests" "$@"
