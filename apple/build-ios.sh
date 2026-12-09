#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
for arch in aarch64-apple-ios aarch64-apple-ios-sim; do
    cargo build --locked --release --lib --target "$arch"
done
mkdir -p target/apple
stage=$(mktemp -d target/apple/build.XXXXXX)
trap 'rm -rf "$stage"' EXIT
xcodebuild -create-xcframework \
 -library target/aarch64-apple-ios/release/libtf_scratch.a -headers apple/include \
 -library target/aarch64-apple-ios-sim/release/libtf_scratch.a -headers apple/include \
 -output "$stage/TheFlowCore.xcframework"
rm -rf target/apple/TheFlowCore.xcframework
mv "$stage/TheFlowCore.xcframework" target/apple/
cd apple
ln -sfn ../target/apple/TheFlowCore.xcframework TheFlowCore.xcframework
xcodegen generate
