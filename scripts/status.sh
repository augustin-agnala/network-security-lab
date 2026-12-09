#!/usr/bin/env bash
# status.sh : état du lab (lecture seule) : réseaux, pont OVS et VLAN par port, machines.
set -uo pipefail
# shellcheck source=scripts/lib.sh
. "$(dirname "$0")/lib.sh"

echo "== Réseaux libvirt"
virsh net-list --all 2>/dev/null | grep -E "Name|Nom|lab-" || true

if command -v ovs-vsctl >/dev/null; then
  echo
  echo "== Ports du pont $OVS_BRIDGE (tag = VLAN d'accès, trunks = VLAN transportés)"
  for port in $(ovs-vsctl list-ports "$OVS_BRIDGE" 2>/dev/null); do
    printf '%-14s tag=%-4s trunks=%s\n' "$port" \
      "$(ovs-vsctl get port "$port" tag 2>/dev/null)" \
      "$(ovs-vsctl get port "$port" trunks 2>/dev/null)"
  done
fi

echo
echo "== Machines"
printf '%-12s %-10s %-8s %-14s %s\n' "VM" "ÉTAT" "SEGMENT" "IP PRÉVUE" "INSTANTANÉS"
for entry in "${VMS[@]}"; do
  name="$(vm_field "$entry" 1)"
  if vm_exists "$name"; then
    state="$(virsh domstate "$name" 2>/dev/null)"
    snaps="$(virsh snapshot-list "$name" --name 2>/dev/null | paste -sd, -)"
  else
    state="absente"; snaps=""
  fi
  printf '%-12s %-10s %-8s %-14s %s\n' "$name" "$state" "$(vm_field "$entry" 2)" \
    "$(vm_field "$entry" 3)" "${snaps:--}"
done
