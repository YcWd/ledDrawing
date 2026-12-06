#!/bin/sh
set -eu

site_dir="$(cd "$(dirname "$0")" && pwd)"
admin_dist="$(cd "${ADMIN_DIST:?Set ADMIN_DIST to the Admin build output directory}" && pwd)"
if [ ! -f "$admin_dist/index.html" ]; then
  printf '%s\n' "Missing Admin entry point: $admin_dist/index.html" >&2
  exit 1
fi

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
rsync -a --exclude='/deploy.sh' --exclude='/downloads/' --exclude='.DS_Store' --exclude='/.wrangler/' "$site_dir/" "$stage/"
mkdir -p "$stage/admin"
rsync -a --exclude='.DS_Store' "$admin_dist/" "$stage/admin/"
cd "$stage"
wrangler pages deploy . --project-name led-drawing "$@"
