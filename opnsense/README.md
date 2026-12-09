# Pare-feu OPNsense du lab

OPNsense route entre les quatre VLAN et filtre chaque flux. La VM `lab-fw` a deux cartes :

| Carte | Réseau libvirt | Rôle |
|---|---|---|
| `vtnet0` | `lab-wan` (NAT, 10.90.0.0/24) | WAN : sortie vers Internet, adresse 10.90.0.2 |
| `vtnet1` | `lab-trunk`, portgroup `trunk` | VLAN 10, 20, 30, 40 étiquetés |

## 1. Configuration initiale (console série)

L'interface d'assignation des cartes n'a pas d'API : cette partie se fait à la console.

```bash
virsh console lab-fw        # sortie : Ctrl+]
```

1. Option 1 (*Assign interfaces*) : répondre oui à la création de VLAN, créer le VLAN 10 sur `vtnet1` ; WAN = `vtnet0`, LAN = `vtnet1_vlan10`.
2. Option 2 (*Set interface IP address*) : LAN en `10.90.10.1/24`, sans DHCP (les machines ont des adresses fixes) ; WAN en DHCP (le réseau `lab-wan` ne distribue que `10.90.0.2`).
3. Option 3 : changer le mot de passe `root` (le mot de passe par défaut de l'image est public).
4. Mettre à jour le système (option 12) avant toute exposition : l'interface web d'OPNsense est en PHP.

## 2. Accès web et clé d'API

Depuis `lab-admin` (10.90.10.10, VLAN ADMIN) : `https://10.90.10.1`. L'interface web n'est joignable que depuis ADMIN (règle anti-verrouillage d'OPNsense sur l'interface LAN, qui est ici le VLAN 10).

- *Interfaces > WAN* : décocher « Block private networks » (le WAN du lab est lui-même un réseau privé).
- *System > Access > Users* : créer un utilisateur `api-lab` limité aux pages pare-feu, alias et VLAN, puis une clé d'API. La ranger dans `~/.config/lab/opnsense-api` (chmod 600) :

```
key=<a-remplir>
secret=<a-remplir>
```

- *System > Trust > Authorities* : exporter le certificat de l'autorité (`fw-ca.pem`) pour que le script vérifie le TLS.

## 3. VLAN et interfaces restantes

```bash
./apply-rules.py --url https://10.90.10.1 --ca fw-ca.pem --vlans
```

Puis *Interfaces > Assignments* : assigner `vlan 20`, `vlan 30`, `vlan 40` (elles deviennent `opt1`, `opt2`, `opt3`), les activer, les renommer LAN, DMZ, ATTAQUE, adresses `10.90.20.1/24`, `10.90.30.1/24`, `10.90.40.1/24`. La correspondance est notée en tête de `rules.yaml`.

*Services > Unbound DNS* : écouter sur ADMIN, LAN, DMZ et ATTAQUE.

## 4. Règles

```bash
./apply-rules.py --url https://10.90.10.1 --ca fw-ca.pem --dry-run   # ce qui va changer
./apply-rules.py --url https://10.90.10.1 --ca fw-ca.pem
```

Le script crée les alias, puis chaque règle (repérée par `[A1]`, `[L2]`... dans sa description, ce qui le rend relançable), et applique le tout avec un point de retour : sans confirmation, OPNsense revient seul à l'état précédent au bout de 60 s. Le tableau des règles : [docs/regles-pare-feu.md](../docs/regles-pare-feu.md).

## 5. Détection et journaux

- *Services > Intrusion Detection* : activer en mode IDS (alerte seulement) sur DMZ et ATTAQUE, avec les jeux de règles ET open (`emerging-scan`, `emerging-web_server`, `emerging-exploit`).
- *System > Settings > Logging > Remote* : envoyer les journaux `filter` et `suricata` vers `10.90.10.10`, UDP 514. Sur `lab-admin`, ils arrivent dans `/var/log/lab/firewall.log` (configuré par cloud-init).

## 6. Instantané

Une fois tout en place :

```bash
sudo ../scripts/reset-lab.sh --snapshot-fw
```

`reset-lab.sh` ramène ensuite le pare-feu à cet état après chaque exercice.

> Ce script et cette procédure ont été écrits pour ce dépôt à partir de la configuration manuelle du lab d'origine. `apply-rules.py` est vérifié (compilation, lecture de rules.yaml) mais n'a pas été exécuté contre un OPNsense réel : la VM d'origine a été supprimée.
