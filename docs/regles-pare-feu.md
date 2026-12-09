# Règles de pare-feu

Source : [`opnsense/rules.yaml`](../opnsense/rules.yaml). Ce tableau est produit par `opnsense/rules-table.py`.

Principe : chaque segment n'a que les accès dont il a besoin. Les règles sont évaluées en entrée de l'interface du segment source, la première qui correspond s'applique, et tout ce qui n'est autorisé par aucune règle est bloqué par la règle par défaut d'OPNsense.

| Segment | VLAN | Réseau | Passerelle | Rôle |
|---|---|---|---|---|
| WAN | sans | 10.90.0.0/24 | 10.90.0.1 (NAT libvirt) | sortie Internet du pare-feu |
| ADMIN | 10 | 10.90.10.0/24 | 10.90.10.1 | administration, collecte des journaux |
| LAN | 20 | 10.90.20.0/24 | 10.90.20.1 | postes utilisateurs |
| DMZ | 30 | 10.90.30.0/24 | 10.90.30.1 | serveurs exposés |
| ATTAQUE | 40 | 10.90.40.0/24 | 10.90.40.1 | machine d'attaque |

## Alias

| Alias | Contenu |
|---|---|
| NET_ADMIN, NET_LAN, NET_DMZ, NET_ATTAQUE | réseau /24 du segment |
| NET_INTERNES | 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16 (tous les réseaux privés, donc aussi le WAN du lab et le réseau de l'hôte) |
| PORTS_WEB | 80, 443 |
| SYSLOG_COLLECTEUR | 10.90.10.10 |

## Règles

| N° | Interface | Action | Proto | Source | Destination | Port | Journal | Rôle |
|---|---|---|---|---|---|---|---|---|
| A1 | ADMIN | autoriser | any | NET_ADMIN | any | tous | non | ADMIN vers tout (administration du lab) |
| L1 | LAN | autoriser | TCP/UDP | NET_LAN | (self) | 53 | non | LAN vers DNS du pare-feu |
| L2 | LAN | autoriser | TCP | NET_LAN | NET_DMZ | PORTS_WEB | non | LAN vers services web de la DMZ |
| L3 | LAN | bloquer | any | NET_LAN | NET_INTERNES | tous | oui | LAN vers autres segments internes : bloqué |
| L4 | LAN | autoriser | TCP | NET_LAN | any | PORTS_WEB | non | LAN vers Internet (web) |
| D1 | DMZ | autoriser | TCP/UDP | NET_DMZ | (self) | 53 | non | DMZ vers DNS du pare-feu |
| D2 | DMZ | autoriser | UDP | NET_DMZ | (self) | 123 | non | DMZ vers NTP du pare-feu |
| D3 | DMZ | bloquer | any | NET_DMZ | NET_INTERNES | tous | oui | DMZ vers segments internes : bloqué (pas de rebond) |
| D4 | DMZ | autoriser | TCP | NET_DMZ | any | PORTS_WEB | non | DMZ vers Internet (mises à jour) |
| K1 | ATTAQUE | autoriser | any | NET_ATTAQUE | NET_DMZ | tous | oui | ATTAQUE vers DMZ (périmètre des exercices) |
| K2 | ATTAQUE | autoriser | TCP/UDP | NET_ATTAQUE | (self) | 53 | non | ATTAQUE vers DNS du pare-feu |
| K3 | ATTAQUE | bloquer | any | NET_ATTAQUE | NET_INTERNES | tous | oui | ATTAQUE vers LAN, ADMIN, WAN et hôte : bloqué |
| K4 | ATTAQUE | autoriser | TCP | NET_ATTAQUE | any | PORTS_WEB | non | ATTAQUE vers Internet (mises à jour des outils) |

![Flux entre segments](diagrams/flux-autorises.svg)

## Choix et limites

- **Bloquer « les réseaux privés » plutôt que chaque segment** (L3, D3, K3) : une règle de blocage vers NET_INTERNES couvre aussi le WAN du lab et le réseau domestique ou de bureau derrière l'hôte. Un segment ajouté plus tard est bloqué d'office.
- **Les blocages sont journalisés, pas les autorisations courantes** : les journaux restent lisibles et chaque ligne bloquée est un signal à regarder.
- **ATTAQUE n'atteint que la DMZ**, en tout protocole : c'est le périmètre des exercices. K1 est journalisée pour pouvoir comparer ce que Kali envoie à ce que l'IDS remonte.
- **La DMZ n'initie rien vers l'intérieur** (D3) : si un service exposé est compromis, il ne sert pas de rebond.
- **ADMIN a tous les droits** (A1). C'est acceptable dans un lab, pas en production : on y limiterait les ports (SSH, HTTPS, syslog) et les cibles.
- **Pas d'IPv6** : les règles ne couvrent que l'IPv4 ; l'IPv6 est à laisser désactivé sur les interfaces internes (réglage par défaut d'OPNsense pour une interface en adresse fixe IPv4).
- Les règles sont reconstruites pour ce dépôt à partir du lab d'origine, dont le pare-feu était configuré à la main (voir le README).
