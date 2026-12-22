#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
CODE_SIGN_IDENTITY=- ./script/build_and_run.sh --package
mkdir -p dist
ditto -c -k --norsrc --keepParent ".build/distribution/Mac Search.app" dist/Mac-Search.zip
cd dist
shasum -a 256 Mac-Search.zip > Mac-Search.zip.sha256
cat Mac-Search.zip.sha256
