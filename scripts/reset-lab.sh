#!/usr/bin/env bash
# =============================================================================
# reset-lab.sh : remet les machines dans leur état initial après un exercice (idempotent).
#   - VM Linux et Kali : disque overlay recréé depuis l'image de base (quelques secondes),
#     nouvel identifiant cloud-init : la machine refait sa configuration au démarrage ;
#   - pare-feu : retour à l'instantané « configure » s'il existe (pris après la
#     configuration initiale, voir opnsense/README.md), sinon il est laissé tel quel ;
#   - Windows : retour à l'instantané « propre » s'il existe.
# Usage : sudo ./reset-lab.sh [nom-de-vm ...]      (toutes par défaut)
#         sudo ./reset-lab.sh --snapshot-fw        prend l'instantané « configure » du pare-feu
# =============================================================================
set -euo pipefail
# shellcheck source=scripts/lib.sh
. "$(dirname "$0")/lib.sh"
require_root
require_cmds virsh qemu-img

FW_SNAPSHOT="configure"
WIN_SNAPSHOT="propre"

if [ "${1:-}" = "--snapshot-fw" ]; then
  if virsh snapshot-info lab-fw "$FW_SNAPSHOT" >/dev/null 2>&1; then
    run virsh snapshot-delete lab-fw "$FW_SNAPSHOT"
  fi
  run virsh snapshot-create-as lab-fw "$FW_SNAPSHOT" "pare-feu configuré, règles appliquées"
  exit 0
fi

stop_vm() {
  local name="$1"
  [ "$(virsh domstate "$name" 2>/dev/null)" = "running" ] || return 0
  run virsh shutdown "$name" >/dev/null
  for _ in $(seq 30); do
    [ "$(virsh domstate "$name" 2>/dev/null)" = "running" ] || return 0
    sleep 2
  done
  warn "$name ne s'arrête pas proprement : arrêt forcé"
  run virsh destroy "$name" >/dev/null
}

reset_vm() {
  local entry="$1" name type size disk base
  name="$(vm_field "$entry" 1)"; size="$(vm_field "$entry" 6)"; type="$(vm_field "$entry" 7)"
  vm_exists "$name" || { warn "$name n'existe pas (lancer create-vms.sh)"; return 0; }
  disk="$POOL_DIR/$name.qcow2"

  case "$type" in
    opnsense|windows)
      local snap="$FW_SNAPSHOT"
      [ "$type" = windows ] && snap="$WIN_SNAPSHOT"
      if virsh snapshot-info "$name" "$snap" >/dev/null 2>&1; then
        log "$name : retour à l'instantané $snap"
        run virsh snapshot-revert "$name" "$snap" --running
      else
        warn "$name : pas d'instantané $snap, laissé tel quel"
      fi ;;
    debian|ubuntu|kali)
      base="$(qemu-img info --output=json "$disk" | sed -n 's/.*"backing-filename": "\([^"]*\)".*/\1/p' | head -1)"
      [ -n "$base" ] || die "$name : disque sans image de base, réinitialisation impossible"
      log "$name : disque recréé depuis $(basename "$base")"
      stop_vm "$name"
      run rm -f "$disk"
      run qemu-img create -q -f qcow2 -F qcow2 -b "$base" "$disk" "${size}G"
      if [ "$type" = kali ]; then
        customize_kali "$disk" "$(vm_field "$entry" 3)"
      else
        # Nouvel instance-id : cloud-init rejoue la configuration au prochain démarrage.
        make_seed "$name" "$(vm_field "$entry" 3)" "$type"
      fi
      run virsh start "$name" ;;
  esac
}

wanted=("$@")
for entry in "${VMS[@]}"; do
  name="$(vm_field "$entry" 1)"
  if [ "${#wanted[@]}" -gt 0 ] && [[ ! " ${wanted[*]} " =~ \ ${name}\  ]]; then
    continue
  fi
  reset_vm "$entry"
done
log "réinitialisation terminée"
