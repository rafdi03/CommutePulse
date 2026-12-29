#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT_DIR="${ROOT_DIR}/ios-app/Frameworks"
HEADERS_DIR="${ROOT_DIR}/ios-app/build/xc-headers"

cd "${ROOT_DIR}"

rm -rf "${HEADERS_DIR}"
mkdir -p "${HEADERS_DIR}"
cp "${ROOT_DIR}/ios-app/CommutePulse/CommuteCore.h" "${HEADERS_DIR}/CommuteCore.h"

rustup target add aarch64-apple-ios
cargo build --release -p commute-core --target aarch64-apple-ios

rm -rf "${OUT_DIR}/CommuteCore.xcframework"
mkdir -p "${OUT_DIR}"

if [[ "${DEVICE_ONLY:-0}" == "1" ]]; then
  xcodebuild -create-xcframework \
    -library "${ROOT_DIR}/target/aarch64-apple-ios/release/libcommute_core.a" \
    -headers "${HEADERS_DIR}" \
    -output "${OUT_DIR}/CommuteCore.xcframework"
else
  rustup target add aarch64-apple-ios-sim
  cargo build --release -p commute-core --target aarch64-apple-ios-sim
  xcodebuild -create-xcframework \
    -library "${ROOT_DIR}/target/aarch64-apple-ios/release/libcommute_core.a" \
    -headers "${HEADERS_DIR}" \
    -library "${ROOT_DIR}/target/aarch64-apple-ios-sim/release/libcommute_core.a" \
    -headers "${HEADERS_DIR}" \
    -output "${OUT_DIR}/CommuteCore.xcframework"
fi

echo "Built ${OUT_DIR}/CommuteCore.xcframework successfully."
