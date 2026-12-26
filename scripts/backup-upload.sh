#!/usr/bin/env bash
# A completion marker is sent only after both downloads match their digests.
set -euo pipefail
dir=$(realpath "${1:?verified snapshot directory required}")
bucket=${KIQSIDE_BACKUP_URI:?set s3://bucket/prefix}
[[ "$bucket" =~ ^s3://[a-z0-9.-]+(/[A-Za-z0-9._/-]*)?$ ]]
test -f "$dir/verified"
cd "$dir"
sha256sum -c SHA256SUMS
target="${bucket%/}/$(basename "$dir")"
options=(--only-show-errors)
if [[ -n ${KIQSIDE_S3_ENDPOINT:-} ]]; then
  [[ $KIQSIDE_S3_ENDPOINT == https://* || $KIQSIDE_S3_ENDPOINT == http://127.0.0.1:* ]]
  options+=(--endpoint-url "$KIQSIDE_S3_ENDPOINT")
fi
for f in postgres.dump dump.rdb SHA256SUMS; do
  aws s3 cp "$f" "$target/$f" "${options[@]}"
  aws s3 cp "$target/$f" - "${options[@]}" | cmp "$f" -
done
aws s3 cp verified "$target/verified" "${options[@]}"
