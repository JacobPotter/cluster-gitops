# Deletes one preview's uploaded files. Run by the media-cleanup Job.
set -eu

# Without credentials Medusa never started, so nothing was uploaded. Failing here
# would block deleting the preview.
if [ -z "${AWS_ACCESS_KEY_ID:-}" ] || [ -z "${S3_BUCKET:-}" ]; then
  echo "No storage credentials, nothing to delete"
  exit 0
fi

# Never the whole bucket, which all previews share.
number="${S3_PREFIX#pr-}"
number="${number%/}"
case "$number" in
  '' | *[!0-9]*) echo "Refusing to delete prefix '$S3_PREFIX'" >&2; exit 1 ;;
esac

aws s3 rm --recursive "s3://$S3_BUCKET/pr-$number/" --endpoint-url "$S3_ENDPOINT"
echo "Deleted uploads under pr-$number/"
