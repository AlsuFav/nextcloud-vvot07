#!/usr/bin/env bash
# Создаёт обычный статический INI для одного хоста в текущем root-модуле.
set -euo pipefail
cd "$(dirname "$0")"
ip="$(terraform output -raw vm_public_ip)"
domain="$(terraform output -raw domain)"
if [[ ! "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ || ! "$domain" =~ ^files\.vvot[0-9]+\.itiscl\.ru$ ]]; then
    echo "Проверьте значения terraform output после успешного apply." >&2
    exit 1
fi
printf '[nextcloud]\nnc ansible_host=%s ansible_user=ubuntu nc_domain=%s\n' "$ip" "$domain" > inventory.ini
cat inventory.ini
