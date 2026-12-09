#!/usr/bin/env bash
# =============================================================================
# destroy-lab.sh : retire le lab de l'hôte (idempotent).
#   - arrête et supprime les VM du lab (définition, instantanés, disques overlay, seeds) ;
#   - supprime les réseaux libvirt et le pont Open vSwitch ;
#   - garde les images de base (re-création rapide), sauf avec --purge-images.
# Ne touche qu'aux objets nommés dans lab.conf.
# =============================================================================
set -euo pipefail
# shellcheck source=scripts/lib.sh
. "$(dirname "$0")/lib.sh"
require_root
require_cmds virsh

PURGE_IMAGES=0
[ "${1:-}" = "--purge-images" ] && PURGE_IMAGES=1

for entry in "${VMS[@]}"; do
  name="$(vm_field "$entry" 1)"
  if vm_exists "$name"; then
    log "suppression de $name"
    [ "$(virsh domstate "$name")" = "running" ] && run virsh destroy "$name"
    while read -r snap; do
      [ -n "$snap" ] && run virsh snapshot-delete "$name" "$snap"
    done < <(virsh snapshot-list "$name" --name 2>/dev/null)
    run virsh undefine "$name" --nvram 2>/dev/null || run virsh undefine "$name"
  fi
  run rm -rf "$POOL_DIR/$name.qcow2" "$POOL_DIR/$name-seed" "$POOL_DIR/$name-seed.iso"
done

for net in "$NET_TRUNK" "$NET_WAN" lab-flat; do
  if net_exists "$net"; then
    log "suppression du réseau $net"
    net_active "$net" && run virsh net-destroy "$net"
    run virsh net-undefine "$net"
  fi
done

if command -v ovs-vsctl >/dev/null; then
  run ovs-vsctl --if-exists del-br "$OVS_BRIDGE"
fi

if [ "$PURGE_IMAGES" = 1 ]; then
  log "suppression des images de base ($IMG_DIR)"
  run rm -rf "$IMG_DIR"
fi
log "lab retiré"
