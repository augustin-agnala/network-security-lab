#!/usr/bin/env bash
# =============================================================================
# create-vms.sh : crée les machines du lab (idempotent).
#
# Principe : une image de base par système (téléchargée une fois, somme vérifiée), puis un
# disque « overlay » qcow2 par VM adossé à cette image. Créer, réinitialiser ou supprimer
# une VM coûte quelques secondes et quelques Mo.
#   - Debian, Ubuntu : images cloud officielles + cloud-init (IP fixe, clé SSH, paquets) ;
#   - Kali : image QEMU officielle, IP fixe écrite par virt-customize ;
#   - OPNsense : image nano (console série), une carte WAN + une carte trunk ;
#   - Windows : image fournie par l'utilisateur (licence), ignorée si absente.
# Une VM qui existe déjà n'est pas touchée.
# Usage : sudo ./create-vms.sh [nom-de-vm ...]     (toutes par défaut)
# =============================================================================
set -euo pipefail
# shellcheck source=scripts/lib.sh
. "$(dirname "$0")/lib.sh"
require_root
require_cmds virsh virt-install qemu-img cloud-localds virt-customize curl sha256sum sha512sum 7z bunzip2

run mkdir -p "$POOL_DIR" "$IMG_DIR"
[ -s "$SSH_PUBKEY_FILE" ] || die "clé SSH publique introuvable : $SSH_PUBKEY_FILE"

# --- Images de base ------------------------------------------------------------------
# fetch <url> <fichier> [url des sommes] [commande de somme]
fetch() {
  local url="$1" out="$2" sums="${3:-}" algo="${4:-sha256sum}" name
  if [ -s "$out" ]; then
    return 0
  fi
  log "téléchargement $(basename "$url")"
  run curl -fL --retry 3 -o "$out.part" "$url"
  if [ -n "$sums" ] && [ "$DRY_RUN" != 1 ]; then
    name="$(basename "$url")"
    curl -fsSL "$sums" | grep -E " \*?${name}\$" | sed "s# \*\?${name}\$#  $out.part#" | "$algo" -c - \
      || die "somme de contrôle invalide pour $name"
  fi
  run mv "$out.part" "$out"
}

base_image() { # base_image <type> : affiche le chemin de l'image de base, la prépare si besoin
  local t="$1" f
  case "$t" in
    debian) f="$IMG_DIR/debian-12.qcow2"; fetch "$DEBIAN_URL" "$f" "$DEBIAN_SUMS" sha512sum ;;
    ubuntu) f="$IMG_DIR/ubuntu-24.04.qcow2"; fetch "$UBUNTU_URL" "$f" "$UBUNTU_SUMS" sha256sum ;;
    kali)
      f="$IMG_DIR/kali-${KALI_VERSION}.qcow2"
      if [ ! -s "$f" ]; then
        fetch "$KALI_URL" "$IMG_DIR/kali.7z"
        local tmp; tmp="$(mktemp -d "$IMG_DIR/kali-extract.XXXX")"
        run 7z x -y -o"$tmp" "$IMG_DIR/kali.7z" >/dev/null
        run qemu-img convert -O qcow2 "$(find "$tmp" -name '*.qcow2' | head -1)" "$f"
        run rm -rf "$tmp"
      fi ;;
    opnsense)
      f="$IMG_DIR/opnsense-${OPNSENSE_VERSION}.qcow2"
      if [ ! -s "$f" ]; then
        fetch "$OPNSENSE_URL" "$IMG_DIR/opnsense.img.bz2"
        run bunzip2 -kf "$IMG_DIR/opnsense.img.bz2"
        run qemu-img convert -f raw -O qcow2 "$IMG_DIR/opnsense.img" "$f"
        run rm -f "$IMG_DIR/opnsense.img"
      fi ;;
    windows)
      f="$WINDOWS_IMAGE"
      [ -s "$f" ] || return 1 ;;
    *) die "type d'image inconnu : $t" ;;
  esac
  printf '%s\n' "$f"
}

# --- Création ------------------------------------------------------------------------
create_vm() {
  local entry="$1" name pg ip ram cpu size type base disk
  name="$(vm_field "$entry" 1)"; pg="$(vm_field "$entry" 2)"; ip="$(vm_field "$entry" 3)"
  ram="$(vm_field "$entry" 4)"; cpu="$(vm_field "$entry" 5)"; size="$(vm_field "$entry" 6)"
  type="$(vm_field "$entry" 7)"

  if vm_exists "$name"; then
    log "$name existe déjà : rien à faire"
    return 0
  fi
  if ! base="$(base_image "$type")"; then
    warn "$name : image $type absente, VM ignorée"
    return 0
  fi
  disk="$POOL_DIR/$name.qcow2"
  log "création de $name ($type, $ip, $pg)"
  make_overlay "$base" "$disk" "$size"

  local common=(--name "$name" --memory "$ram" --vcpus "$cpu" --import --noautoconsole
                --graphics none --disk "path=$disk,format=qcow2,bus=virtio")
  case "$type" in
    debian|ubuntu)
      make_seed "$name" "$ip" "$type"
      local osinfo=debian12
      [ "$type" = ubuntu ] && osinfo=ubuntu24.04
      run virt-install "${common[@]}" --osinfo "$osinfo" \
        --disk "path=$POOL_DIR/$name-seed.iso,device=cdrom" \
        --network "network=$NET_TRUNK,portgroup=$pg,model=virtio" ;;
    kali)
      customize_kali "$disk" "$ip"
      run virt-install "${common[@]}" --osinfo debian12 \
        --network "network=$NET_TRUNK,portgroup=$pg,model=virtio" ;;
    opnsense)
      # 1re carte = WAN (NAT libvirt), 2e carte = trunk des quatre VLAN.
      run virt-install "${common[@]}" --osinfo "${OPNSENSE_OSINFO:-freebsd14.0}" \
        --network "network=$NET_WAN,model=virtio" \
        --network "network=$NET_TRUNK,portgroup=trunk,model=virtio" \
        --console pty,target_type=serial ;;
    windows)
      run virt-install --name "$name" --memory "$ram" --vcpus "$cpu" --import --noautoconsole \
        --osinfo win10 --disk "path=$disk,format=qcow2,bus=sata" \
        --network "network=$NET_TRUNK,portgroup=$pg,model=e1000e" \
        --graphics spice,listen=127.0.0.1 --video qxl ;;
  esac
}

wanted=("$@")
for entry in "${VMS[@]}"; do
  name="$(vm_field "$entry" 1)"
  if [ "${#wanted[@]}" -gt 0 ] && [[ ! " ${wanted[*]} " =~ \ ${name}\  ]]; then
    continue
  fi
  create_vm "$entry"
done

log "terminé. État : $(dirname "$0")/status.sh"
log "pare-feu : configuration initiale par la console série (virsh console lab-fw), voir opnsense/README.md"
