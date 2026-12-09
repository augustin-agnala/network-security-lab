#!/usr/bin/env bash
# lib.sh : fonctions communes aux scripts du lab. À sourcer.
# shellcheck disable=SC2034  # variables utilisées par les scripts qui sourcent ce fichier

LAB_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lab.conf
. "${LAB_CONF:-$LAB_ROOT/lab.conf}"

DRY_RUN="${DRY_RUN:-0}"

log()  { printf '[+] %s\n' "$*" >&2; }
warn() { printf '[!] %s\n' "$*" >&2; }
die()  { printf '[x] %s\n' "$*" >&2; exit 1; }

# Exécute une commande, ou l'affiche seulement en mode DRY_RUN=1.
run() {
  if [ "$DRY_RUN" = 1 ]; then
    printf '    (simulation) %s\n' "$*" >&2
  else
    "$@"
  fi
}

require_root() { [ "$(id -u)" -eq 0 ] || die "à lancer avec sudo"; }

require_cmds() {
  local c missing=()
  for c in "$@"; do command -v "$c" >/dev/null || missing+=("$c"); done
  [ "${#missing[@]}" -eq 0 ] || die "commandes manquantes : ${missing[*]} (voir README, prérequis)"
}

# Découpe une entrée de VMS : nom|portgroup|ip|ram|vcpu|disque|image
vm_field() {
  local entry="$1" idx="$2"
  cut -d'|' -f"$idx" <<<"$entry"
}

# Passerelle d'un segment : .1 du /24 (OPNsense), .1 aussi côté WAN (libvirt).
gateway_of() {
  local ip="$1"
  printf '%s.1\n' "${ip%.*}"
}

vm_exists()   { virsh dominfo "$1" >/dev/null 2>&1; }
net_exists()  { virsh net-info "$1" >/dev/null 2>&1; }
net_active()  { [ "$(virsh net-info "$1" 2>/dev/null | awk '/^Active:/ {print $2}')" = yes ]; }

# --- Disques et cloud-init -----------------------------------------------------------
make_overlay() { # make_overlay <base> <disque> <taille Go>
  run qemu-img create -q -f qcow2 -F qcow2 -b "$1" "$2" "${3}G"
}

render() { # render <modèle> <fichier> clé=valeur...
  local tpl="$1" out="$2" kv k v content
  # Bash 5.2 : sans cela, un « & » dans la valeur serait remplacé par le motif trouvé.
  shopt -u patsub_replacement 2>/dev/null || true
  content="$(cat "$tpl")"
  shift 2
  for kv in "$@"; do
    k="${kv%%=*}"; v="${kv#*=}"
    content="${content//@${k}@/$v}"
  done
  printf '%s\n' "$content" > "$out"
}

make_seed() { # make_seed <nom> <ip> <type> : image cloud-init (NoCloud)
  local name="$1" ip="$2" type="$3" dir pkgs extra SSH_PUBKEY
  SSH_PUBKEY="$(cat "$SSH_PUBKEY_FILE")"
  dir="$POOL_DIR/$name-seed"
  mkdir -p "$dir"
  case "$type" in
    debian) # cible exposée en DMZ : un site web et SSH
      pkgs="nginx, openssh-server, curl"
      extra="runcmd:
  - [systemctl, enable, --now, nginx]" ;;
    ubuntu) # poste d'administration : reçoit les journaux du pare-feu (syslog UDP 514)
      pkgs="rsyslog, nmap, tcpdump, curl, jq"
      extra="write_files:
  - path: /etc/rsyslog.d/10-lab-remote.conf
    content: |
      module(load=\"imudp\")
      input(type=\"imudp\" port=\"514\")
      if \$fromhost-ip == '${NET_ADMIN}.1' then /var/log/lab/firewall.log
      & stop
runcmd:
  - [mkdir, -p, /var/log/lab]
  - [chown, syslog:adm, /var/log/lab]
  - [systemctl, restart, rsyslog]" ;;
  esac
  render "$LAB_ROOT/cloud-init/user-data.tpl" "$dir/user-data" \
    "HOSTNAME=$name" "SSH_PUBKEY=$SSH_PUBKEY" "PACKAGES=$pkgs" "EXTRA=$extra"
  render "$LAB_ROOT/cloud-init/network-config.tpl" "$dir/network-config" \
    "IP=$ip" "GATEWAY=$(gateway_of "$ip")"
  render "$LAB_ROOT/cloud-init/meta-data.tpl" "$dir/meta-data" \
    "HOSTNAME=$name" "STAMP=$(date +%s)"
  run cloud-localds --network-config "$dir/network-config" \
    "$POOL_DIR/$name-seed.iso" "$dir/user-data" "$dir/meta-data"
}

# Kali n'a pas cloud-init : IP fixe écrite dans un profil NetworkManager, mot de passe par
# défaut expiré (changement imposé à la première connexion).
customize_kali() {
  local disk="$1" ip="$2" gw nm
  gw="$(gateway_of "$ip")"
  nm="$(mktemp)"
  printf '[connection]\nid=lab\ntype=ethernet\nautoconnect=true\n\n[ipv4]\nmethod=manual\naddress1=%s/24,%s\ndns=%s;\n\n[ipv6]\nmethod=disabled\n' \
    "$ip" "$gw" "$gw" > "$nm"
  run virt-customize -q -a "$disk" \
    --hostname lab-kali \
    --upload "$nm:/etc/NetworkManager/system-connections/lab.nmconnection" \
    --chmod "0600:/etc/NetworkManager/system-connections/lab.nmconnection" \
    --run-command 'passwd -e kali'
  rm -f "$nm"
}
