#!/bin/sh
set -eu
mc alias set local http://minio:9000 "$MINIO_ROOT_USER" "$MINIO_ROOT_PASSWORD" >/dev/null
mc mb --ignore-existing local/dvizzh-updates
umask 077
if [ ! -s /credentials/reader ]; then
  cat /proc/sys/kernel/random/uuid > /credentials/reader
fi
mc admin user add local dvizzh-update-reader "$(cat /credentials/reader)" >/dev/null
cat > /tmp/reader.json <<'EOF'
{"Version":"2012-10-17","Statement":[
  {"Effect":"Allow","Action":["s3:GetObject"],"Resource":["arn:aws:s3:::dvizzh-updates/android/*"]},
  {"Effect":"Allow","Action":["s3:ListBucket"],"Resource":["arn:aws:s3:::dvizzh-updates"]}
]}
EOF
mc admin policy create local dvizzh-update-read /tmp/reader.json
mc admin policy attach local dvizzh-update-read --user dvizzh-update-reader
chown 65534:65534 /credentials/reader

# The public reader never receives this volume or the writer's credentials.
if [ ! -s /publisher/writer ]; then
  cat /proc/sys/kernel/random/uuid > /publisher/writer
fi
mc admin user add local dvizzh-update-writer "$(cat /publisher/writer)" >/dev/null
cat > /tmp/writer.json <<'EOF'
{"Version":"2012-10-17","Statement":[
  {"Effect":"Allow","Action":["s3:GetObject","s3:PutObject","s3:AbortMultipartUpload"],"Resource":["arn:aws:s3:::dvizzh-updates/android/*"]},
  {"Effect":"Allow","Action":["s3:ListBucket"],"Resource":["arn:aws:s3:::dvizzh-updates"]}
]}
EOF
mc admin policy create local dvizzh-update-write /tmp/writer.json
mc admin policy attach local dvizzh-update-write --user dvizzh-update-writer
touch /publisher/lock
chown 65534:65534 /publisher/writer /publisher/lock
