#!/bin/bash
# Fails if the app could reach the network, writes logs, or pulls in outside packages.
cd "$(dirname "$0")/.." || exit 1
pattern='URLSession|URLRequest|NWConnection|NWPath|import (Network|WebKit|CloudKit|OSLog|os)\b|https?://|\bprint\(|NSLog|os_log|Logger\(|debugPrint|dump\('
if grep -rnE "$pattern" ClassLedger --include='*.swift'; then
  echo "Found network or logging code." && exit 1
fi
if grep -q 'XCRemoteSwiftPackageReference' ClassLedger.xcodeproj/project.pbxproj; then
  echo "Found an outside package." && exit 1
fi
echo "No network code, logging or outside packages."
