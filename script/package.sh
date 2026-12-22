#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in
    ""|--signed) ;;
    *) echo "usage: $0 [--signed]" >&2; exit 2 ;;
esac
CODE_SIGN_IDENTITY=- ./script/build_and_run.sh --package
mkdir -p dist
rm -f dist/Mac-Search.zip.sig
ditto -c -k --norsrc --keepParent ".build/distribution/Mac Search.app" dist/Mac-Search.zip
cd dist
shasum -a 256 Mac-Search.zip > Mac-Search.zip.sha256
cat Mac-Search.zip.sha256
if [[ "${1:-}" == --signed ]]; then
    cd ..
    swift script/sign-update.swift
fi
