#!/usr/bin/env bash
set -Eeuo pipefail

mkdir -p /run/sshd
ssh-keygen -A
/usr/sbin/sshd -t

# Cron körs som bakgrundstjänst. SSHD hålls i förgrunden så containern lever.
service cron start
exec /usr/sbin/sshd -D -e
