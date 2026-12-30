#!/bin/bash
# Provision the release account once, or refresh its forced command without rotating keys.
set -euo pipefail
umask 077
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
cd "$(dirname "$0")"
[[ $EUID == 0 ]] || { echo "Run using sudo" >&2; exit 1; }
[[ $# == 0 || $# == 2 ]] || { echo "Usage: sudo bash install.sh [APP_BIND_HOST APP_PORT]" >&2; exit 1; }
user=dvizh-deploy
home=/home/$user
base=/srv/projects/dvizh
sudoers=/etc/sudoers.d/$user
command=/usr/local/sbin/dvizh-apply
[[ -s $base/.env && ! -L $base/.env && ! -L $base/deploy && ! -L $home ]]
bash -n apply.sh

if id "$user" >/dev/null 2>&1; then
    [[ $(getent passwd "$user" | cut -d: -f6) == "$home" && -f $sudoers &&
       -f $home/.ssh/authorized_keys && ! -L $home/.ssh ]]
    grep -Fq "restrict,command=\"sudo -n -H $command\" " "$home/.ssh/authorized_keys"
else
    [[ ! -e $home && ! -e $sudoers && ! -e $command ]]
    read -r type key _ < deploy.pub
    [[ $type == ssh-ed25519 && $key =~ ^[a-zA-Z0-9+/=]+$ ]]
    ssh-keygen -lf deploy.pub
    tmp=$(mktemp -d)
    trap 'rm -rf -- "$tmp"' EXIT
    printf '%s ALL=(root) NOPASSWD: %s ""\n' "$user" "$command" > "$tmp/policy"
    visudo -cf "$tmp/policy"
    printf 'restrict,command="sudo -n -H %s" %s %s github-actions\n' "$command" "$type" "$key" > "$tmp/authorized_keys"
    useradd --create-home --shell /bin/bash "$user"
    chown root:root "$home"
    chmod 755 "$home"
    install -d -o root -g root -m 755 "$home/.ssh"
    install -o root -g root -m 644 "$tmp/authorized_keys" "$home/.ssh/authorized_keys"
    install -o root -g root -m 440 "$tmp/policy" "$sudoers"
fi

install -d -o root -g root -m 700 "$base/deploy"
exec 9>"$base/deploy/apply.lock"
flock -n 9 || { echo "Deployment in progress" >&2; exit 1; }
chmod 600 "$base/.env"
python3 -I - "$base/.env" "$@" <<'PY'
from ipaddress import IPv4Address
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
text = path.read_text()
keys = ("APP_BIND_HOST", "APP_PORT")
values = dict(zip(keys, sys.argv[2:]))
missing = []
for key in keys:
    entries = re.findall(rf"(?m)^[ \t]*(?:export[ \t]+)?{key}[ \t]*=(.*)$", text)
    if len(entries) > 1:
        sys.exit(f"Duplicate {key} in .env")
    if entries:
        values[key] = entries[0].split("#")[0].strip().strip("\"'")
    elif key in values:
        missing.append(f"{key}={values[key]}")
    else:
        sys.exit(f"Missing {key}. Run install.sh APP_BIND_HOST APP_PORT")
if IPv4Address(values["APP_BIND_HOST"]).is_unspecified:
    sys.exit("Use a specific IPv4 address")
if not re.fullmatch(r"[1-9][0-9]{0,4}", values["APP_PORT"]) or int(values["APP_PORT"]) > 65535:
    sys.exit("Invalid APP_PORT")
if missing:
    with path.open("a") as out:
        out.write(("" if text.endswith("\n") else "\n") + "\n".join(missing) + "\n")
PY

install -o root -g root -m 755 apply.sh "$command"
echo 'dvizh-deploy installed. No containers restarted.'
