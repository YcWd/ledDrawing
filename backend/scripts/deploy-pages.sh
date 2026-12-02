#!/bin/sh
set -eu

site_dir="$(cd "$(dirname "$0")/../../frontend/site" && pwd)"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
# Installers are hosted on dl.dazit.top. Local installer copies exceed the Pages asset limit.
rsync -a --exclude='/downloads/' --exclude='.DS_Store' --exclude='/.wrangler/' "$site_dir/" "$stage/"
cd "$stage"
wrangler pages deploy . --project-name led-drawing "$@"
