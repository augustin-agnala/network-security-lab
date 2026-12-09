# network-security-lab

Lab réseau et sécurité virtualisé sur KVM/libvirt : quatre segments en VLAN, un pare-feu OPNsense au centre, une machine d'attaque Kali et des cibles, recréables par script en quelques minutes.

![KVM](https://img.shields.io/badge/KVM-libvirt-334155) ![OPNsense](https://img.shields.io/badge/pare--feu-OPNsense-334155) ![Open vSwitch](https://img.shields.io/badge/VLAN-Open%20vSwitch-334155) ![Bash](https://img.shields.io/badge/scripts-Bash-334155) ![MIT](https://img.shields.io/badge/licence-MIT-334155)

![Topologie du lab](docs/diagrams/topologie.svg)

> **English summary.** A virtualized network security lab on a single KVM/libvirt host: an OPNsense firewall routes and filters four 802.1Q VLANs (admin, users, DMZ, attack) carried by an Open vSwitch bridge. Networks and VMs are created, reset and removed by idempotent shell scripts; firewall rules live in one YAML file pushed through the OPNsense API. Three documented exercises cover reconnaissance, segmentation testing and detection with Suricata.

## Vue d'ensemble

Lab personnel hébergé sur un mini PC de homelab, pour pratiquer la segmentation réseau et la sécurité offensive et défensive sans rien exposer ; il a aussi servi à faire découvrir ces sujets à un proche. Une machine d'attaque, des cibles Linux et Windows et un pare-feu qui décide de ce qui passe, sur un seul hôte. Toute la configuration (réseaux, VM, politique de filtrage) est décrite dans des fichiers et rejouable : une cible se réinitialise en quelques secondes.

## Points clés

- **Topologie** : pare-feu OPNsense avec une patte WAN (NAT libvirt) et une patte trunk 802.1Q portant quatre VLAN : ADMIN, LAN, DMZ, ATTAQUE.
- **Réseaux libvirt** : un réseau NAT pour le WAN, un réseau sur pont Open vSwitch avec un portgroup par VLAN (port d'accès) et un portgroup trunk pour le pare-feu.
- **Création des VM** : une image de base par système, téléchargée une fois et vérifiée par somme de contrôle, puis un disque qcow2 overlay par VM. Linux configuré par cloud-init (adresse fixe, clé SSH, paquets), Kali par `virt-customize`.
- **Réinitialisation rapide** : `reset-lab.sh` recrée le disque overlay d'une VM depuis son image de base, ou ramène le pare-feu à son instantané.
- **Politique de filtrage en code** : un seul fichier YAML, appliqué par l'API OPNsense avec point de retour automatique ; le tableau des règles en est généré.
- **Trois exercices** : reconnaissance, test de la segmentation flux par flux, détection avec Suricata et journaux centralisés.
- **Changement réseau de l'hôte protégé** : copie, validation, `netplan try` avec retour automatique, en remplacement d'un script de retour arrière manuel (agrégation de liens).

## Architecture

### Plan d'adressage (fictif)

| Segment | VLAN | Réseau | Passerelle | Machine | Adresse |
|---|---|---|---|---|---|
| WAN | sans | 10.90.0.0/24 | 10.90.0.1 (NAT de l'hôte) | lab-fw (WAN) | 10.90.0.2 |
| ADMIN | 10 | 10.90.10.0/24 | 10.90.10.1 | lab-admin, Ubuntu 24.04 | 10.90.10.10 |
| LAN | 20 | 10.90.20.0/24 | 10.90.20.1 | lab-win, Windows 10 | 10.90.20.40 |
| DMZ | 30 | 10.90.30.0/24 | 10.90.30.1 | lab-web, Debian 12 (nginx, SSH) | 10.90.30.20 |
| ATTAQUE | 40 | 10.90.40.0/24 | 10.90.40.1 | lab-kali, Kali Linux | 10.90.40.10 |

La passerelle de chaque VLAN est l'interface correspondante d'OPNsense. Adresses fixes (cloud-init, profil NetworkManager), sans DHCP : une machine garde son adresse entre deux exercices et les journaux restent comparables.

### Décisions

- **Open vSwitch plutôt qu'un pont Linux** : libvirt n'applique l'étiquette VLAN d'un portgroup que sur un pont OVS. Chaque VM reçoit un port d'accès dans son VLAN et ne peut pas s'étiqueter elle-même dans un autre VLAN (testé dans l'exercice 2).
- **Pont sans adresse côté hôte** : l'hôte ne route pas le lab. La seule sortie est le WAN du pare-feu ; `create-networks.sh` signale une adresse posée par erreur sur le pont.
- **Portgroup par défaut = ATTAQUE** : une VM branchée sans portgroup tombe dans le segment le plus isolé, pas dans ADMIN.
- **Disques overlay** : une VM se recrée en quelques secondes et ne pèse que ses différences avec l'image de base.
- **Politique dans un fichier** : `opnsense/rules.yaml` est la source unique. Le script d'application est relançable (chaque règle est repérée par son identifiant) et OPNsense revient seul en arrière si le pare-feu ne répond plus après le changement.
- **Blocages explicites** : en plus de la règle par défaut, des règles de blocage nommées et journalisées rendent la politique lisible et chaque tentative visible.

### Flux autorisés

![Flux entre segments](docs/diagrams/flux-autorises.svg)

ATTAQUE n'atteint que la DMZ ; la DMZ n'initie rien vers l'intérieur ; LAN n'atteint que les services web de la DMZ ; tous les segments ont le DNS du pare-feu et une sortie web. Tableau complet et justification de chaque règle : [docs/regles-pare-feu.md](docs/regles-pare-feu.md).

## Stack

| Domaine | Outils |
|---|---|
| Virtualisation | KVM, libvirt, `virt-install`, `virt-customize`, qemu-img (qcow2 overlay) |
| Réseau | Open vSwitch (VLAN 802.1Q), netplan |
| Configuration des VM | cloud-init (NoCloud) |
| Pare-feu | OPNsense (filtrage, Unbound, Suricata en IDS, API REST) |
| Journaux | rsyslog |
| Scripts | Bash, Python 3 (PyYAML) |
| Exercices | nmap, nikto, hydra, netcat, tcpdump |

## Démarrage rapide

Prérequis sur l'hôte (Debian ou Ubuntu) : virtualisation matérielle activée, environ 12 Go de RAM libre et 60 Go de disque pour les cinq VM.

```bash
sudo apt install qemu-kvm libvirt-daemon-system virtinst libguestfs-tools \
     openvswitch-switch cloud-image-utils p7zip-full python3-yaml
```

1. Relire `lab.conf` (chemins, clé SSH publique à injecter, image Windows facultative).
2. Réseaux, puis machines. Tous les scripts acceptent `DRY_RUN=1` pour afficher ce qu'ils feraient.

   ```bash
   sudo scripts/create-networks.sh
   sudo scripts/create-vms.sh            # ou : sudo scripts/create-vms.sh lab-fw lab-web
   scripts/status.sh
   ```

3. Pare-feu : configuration initiale à la console, puis VLAN et règles par l'API. Pas à pas dans [opnsense/README.md](opnsense/README.md).
4. Instantané du pare-feu configuré : `sudo scripts/reset-lab.sh --snapshot-fw`.
5. Exercices : [reconnaissance](docs/exercices/01-reconnaissance.md), [segmentation](docs/exercices/02-segmentation.md), [détection](docs/exercices/03-detection.md).
6. Après un exercice : `sudo scripts/reset-lab.sh` (toutes les VM) ou `sudo scripts/reset-lab.sh lab-web`.
7. Retrait : `sudo scripts/destroy-lab.sh` (garde les images de base) ou `--purge-images`.

Windows n'est pas téléchargeable librement : `create-vms.sh` l'ignore si `WINDOWS_IMAGE` ne pointe pas vers une image qcow2 fournie par l'utilisateur. Le mot de passe par défaut de Kali est expiré à la création et doit être changé à la première connexion.

## Structure du dépôt

```
.
├── lab.conf                    paramètres : segments, VM, images (aucun secret)
├── libvirt/networks/
│   ├── lab-wan.xml             NAT, côté WAN du pare-feu
│   ├── lab-trunk.xml           pont OVS, portgroups vlan10 à vlan40 et trunk
│   └── lab-flat.xml            variante simple (un segment, sans pare-feu)
├── cloud-init/                 modèles user-data, network-config, meta-data
├── scripts/
│   ├── lib.sh                  fonctions communes (journal, simulation, cloud-init)
│   ├── create-networks.sh      pont OVS + réseaux libvirt (idempotent)
│   ├── create-vms.sh           images de base, overlays, VM (idempotent)
│   ├── reset-lab.sh            remise à zéro après un exercice
│   ├── destroy-lab.sh          retrait complet du lab
│   └── status.sh               état : réseaux, ports VLAN, VM, instantanés
├── opnsense/
│   ├── README.md               configuration initiale, clé d'API, IDS, journaux
│   ├── rules.yaml              VLAN, alias, règles : source unique
│   ├── apply-rules.py          application par l'API, avec retour automatique
│   └── rules-table.py          génère le tableau Markdown des règles
├── host/
│   ├── netplan-safe-apply.sh   changement réseau de l'hôte avec retour arrière
│   └── bond-example.yaml       exemple d'agrégation de liens (adresses de doc)
└── docs/
    ├── regles-pare-feu.md
    ├── exercices/              01-reconnaissance, 02-segmentation, 03-detection
    └── diagrams/               sources Graphviz (.dot) et SVG générés
```

## État du projet

- Code reconstruit et nettoyé à partir des fichiers du lab d'origine, avec les mêmes choix techniques (libvirt, images cloud, VLAN sur un trunk vers OPNsense, réinitialisation rapide) ; origine de chaque élément dans le tableau ci-dessous.
- Versions précédentes : un seul réseau NAT libvirt sans pare-feu entre les machines, monté par un script Bash ; puis les machines dans un VLAN derrière une VM OPNsense configurée à la main. Ces VM ont été supprimées le 27/11/2026 pour libérer de l'espace disque (83 Go).
- Validation statique : scripts conformes à `shellcheck` et `bash -n`, définitions réseau validées par `virt-xml-validate`, modèles cloud-init générés en YAML valide, `apply-rules.py` compile.
- Rendu cloud-init testé en simulation (`DRY_RUN=1`), ce qui a révélé un piège de Bash 5.2 (un `&` dans le texte à insérer remplacé par le motif cherché).
- Rejeu complet sur un hôte depuis la reconstruction : non fait. `apply-rules.py` n'a jamais été exécuté contre un OPNsense réel.
- Exercices : les fiches décrivent des résultats attendus, pas des relevés.

| Élément | Origine |
|---|---|
| Réseau NAT simple, quatre VM (Kali, Debian, Ubuntu, Windows 10), images cloud + `virt-customize` | lab d'origine, réécrit (`lab-flat.xml`, `create-vms.sh`) |
| VLAN sur un trunk vers une VM OPNsense, portgroups libvirt | lab d'origine (un seul VLAN), étendu à quatre |
| Pare-feu, VLAN, règles | configurés à la main dans le lab d'origine ; reconstruits ici en YAML + API |
| Pont Open vSwitch, cloud-init NoCloud, disques overlay, instantanés | nouveaux dans cette version |
| `reset-lab.sh`, `destroy-lab.sh`, `status.sh` | nouveaux |
| Retour arrière réseau de l'hôte | script manuel d'origine, remplacé par `netplan-safe-apply.sh` |
| Exercices | rédigés pour ce dépôt à partir de la pratique du lab |
| Adresses | toutes fictives (10.90.0.0/16 et plage de documentation 192.0.2.0/24) |

## Mon rôle

Projet personnel, mené seul : conception de la topologie et de la politique de filtrage, définitions libvirt, scripts et outillage OPNsense, rédaction des exercices.

## Licence

[MIT](LICENSE). Les images de systèmes (Debian, Ubuntu, Kali, OPNsense, Windows) restent sous leurs licences respectives et ne sont pas distribuées ici.
