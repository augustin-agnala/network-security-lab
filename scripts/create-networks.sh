#!/usr/bin/env bash
# =============================================================================
# create-networks.sh : crée les réseaux du lab (idempotent).
#   1) pont Open vSwitch br-lab, sans adresse côté hôte : l'hôte ne route pas le lab ;
#   2) réseaux libvirt lab-wan (NAT) et lab-trunk (portgroups VLAN sur br-lab) ;
#   3) option --flat : réseau simple lab-flat (un seul segment, sans pare-feu).
# Relancer le script ne change rien si tout existe déjà.
# =============================================================================
set -euo pipefail
# shellcheck source=scripts/lib.sh
. "$(dirname "$0")/lib.sh"
require_root
require_cmds virsh ovs-vsctl

NETS=("$NET_WAN" "$NET_TRUNK")
[ "${1:-}" = "--flat" ] && NETS+=("lab-flat")

log "pont Open vSwitch $OVS_BRIDGE"
run ovs-vsctl --may-exist add-br "$OVS_BRIDGE"
run ip link set "$OVS_BRIDGE" up

for net in "${NETS[@]}"; do
  xml="$LAB_ROOT/libvirt/networks/$net.xml"
  [ -f "$xml" ] || die "définition absente : $xml"
  if net_exists "$net"; then
    log "réseau $net déjà défini"
  else
    log "définition du réseau $net"
    run virsh net-define "$xml"
  fi
  run virsh net-autostart "$net"
  if net_active "$net"; then
    log "réseau $net déjà actif"
  else
    run virsh net-start "$net"
  fi
done

# Garde-fou : le pont du lab ne doit porter aucune adresse côté hôte, sinon l'hôte
# deviendrait joignable depuis le segment d'attaque.
if ip -4 addr show dev "$OVS_BRIDGE" 2>/dev/null | grep -q 'inet '; then
  warn "$OVS_BRIDGE porte une adresse IPv4 côté hôte : à retirer (ip addr flush dev $OVS_BRIDGE)"
fi

virsh net-list --all
