#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
if [[ ! -f .build/Sparkle.zip ]]; then
  curl -fsSL --retry 2 https://github.com/sparkle-project/Sparkle/releases/download/2.11.1/Sparkle-for-Swift-Package-Manager.zip -o .build/Sparkle.zip
fi
echo 'a2117a9371eae8058cee212525e16c0613b553ab068e66e70642e3b0a3ef9628  .build/Sparkle.zip' | shasum -a 256 -c -
