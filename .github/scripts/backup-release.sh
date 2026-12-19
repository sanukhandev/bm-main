#!/usr/bin/env bash
set -euo pipefail
umask 077
target=${1:?Deployment directory is required}
revision=${2:?Revision is required}
application=${3:?Application name is required}
if [[ "$target" != /* || "$target" == / || "$target" == *..* ]]; then
  echo "Deployment directory must be an absolute, non-root path." >&2
  exit 1
fi
if [[ ! "$revision" =~ ^[a-fA-F0-9]{40}$ || ! "$application" =~ ^(backend|frontend)$ ]]; then
  echo "Invalid release identifier." >&2
  exit 1
fi
mkdir -p "$target/.deploy"
archive="$target/.deploy/$application-backup-$revision.tar.gz"
temporary="$archive.tmp"
trap 'rm -f "$temporary"' EXIT
tar -czf "$temporary" -C "$target" \
  --exclude='./.deploy' --exclude='./.git' --exclude='./.env' \
  --exclude='./.env.*' --exclude='./storage' .
mv "$temporary" "$archive"
echo "Application backup saved to $archive"
