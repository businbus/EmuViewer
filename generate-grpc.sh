#!/bin/zsh
# Rebuilds Sources/EmuViewer/Generated. Only needed when a new emulator changes its .proto file.
# Needs protoc: brew install protobuf
set -e
cd "${0:A:h}"
cp "$HOME/Library/Android/sdk/emulator/lib/emulator_controller.proto" Protos/
PROTOC_PATH="$(command -v protoc)" swift package --allow-writing-to-package-directory \
  generate-grpc-code-from-protos --no-servers --output-path Sources/EmuViewer/Generated -- Protos/emulator_controller.proto
