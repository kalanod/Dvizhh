#!/bin/sh
set -eu
umask 077
for value in "${SEAWEEDFS_ACCESS_KEY:?}" "${SEAWEEDFS_SECRET_KEY:?}"; do
    case "$value" in
        *[!A-Za-z0-9._+/=-]*) echo "Invalid local S3 admin credentials" >&2; exit 1 ;;
    esac
done
printf '{"identities":[{"name":"admin","credentials":[{"accessKey":"%s","secretKey":"%s"}],"actions":["Admin","Read","Write","List","Tagging"]}]}' \
    "$SEAWEEDFS_ACCESS_KEY" "$SEAWEEDFS_SECRET_KEY" > /tmp/s3.json
unset SEAWEEDFS_ACCESS_KEY SEAWEEDFS_SECRET_KEY value
exec weed mini -dir=/data -ip.bind=0.0.0.0 -admin.ui=false -s3.iam=true -s3.iam.readOnly=false \
    -s3.config=/tmp/s3.json
