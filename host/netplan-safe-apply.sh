#!/usr/bin/env bash
# =============================================================================
# netplan-safe-apply.sh : applique une nouvelle configuration réseau de l'hôte avec un
# retour arrière garanti (agrégation de liens, pont pour le lab, VLAN...).
#
# Origine : la première version était un simple script de retour arrière, lancé à la main,
# pour la configuration d'agrégation (bond) de l'hôte. Ici le retour arrière est prévu
# AVANT le changement :
#   1) copie datée de /etc/netplan ;
#   2) validation de la syntaxe (netplan generate) ;
#   3) netplan try : sans confirmation dans le délai, l'ancienne configuration revient seule ;
#   4) sous-commande rollback : restaure la dernière copie à la main.
# Usage : sudo ./netplan-safe-apply.sh apply nouveau.yaml [délai en s]
#         sudo ./netplan-safe-apply.sh rollback
# =============================================================================
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "à lancer avec sudo" >&2; exit 1; }

BACKUP_ROOT="/var/backups/netplan"
ACTION="${1:-}"

case "$ACTION" in
  apply)
    NEW="${2:?fichier netplan à appliquer}"
    TIMEOUT="${3:-120}"
    [ -f "$NEW" ] || { echo "fichier introuvable : $NEW" >&2; exit 1; }
    stamp="$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$BACKUP_ROOT/$stamp"
    cp -a /etc/netplan/. "$BACKUP_ROOT/$stamp/"
    ln -sfn "$BACKUP_ROOT/$stamp" "$BACKUP_ROOT/last"
    echo "copie de sauvegarde : $BACKUP_ROOT/$stamp"

    install -m 600 "$NEW" "/etc/netplan/$(basename "$NEW")"
    if ! netplan generate; then
      echo "syntaxe invalide : retour à la copie" >&2
      rm -f "/etc/netplan/$(basename "$NEW")"
      exit 1
    fi
    # Lancer depuis une console locale ou tmux : la session SSH peut tomber pendant l'essai.
    echo "essai pendant ${TIMEOUT} s : appuyer sur Entrée pour confirmer, sinon retour automatique"
    netplan try --timeout "$TIMEOUT"
    ;;
  rollback)
    [ -d "$BACKUP_ROOT/last" ] || { echo "aucune copie dans $BACKUP_ROOT" >&2; exit 1; }
    echo "restauration de $(readlink -f "$BACKUP_ROOT/last")"
    find /etc/netplan -maxdepth 1 -name '*.yaml' -delete
    cp -a "$BACKUP_ROOT/last/." /etc/netplan/
    chmod 600 /etc/netplan/*.yaml
    netplan apply
    ip -br address
    ;;
  *)
    echo "usage : $0 apply <fichier.yaml> [délai] | rollback" >&2
    exit 2
    ;;
esac
