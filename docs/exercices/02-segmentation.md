# Exercice 2 : tester la segmentation

**Objectif** : vérifier, flux par flux, que le tableau des règles est bien celui qui s'applique. Un test par ligne de la [matrice des flux](../regles-pare-feu.md).

## Méthode

Depuis chaque segment, on tente chaque destination et on note le résultat. `nc -zv -w 3 <ip> <port>` pour TCP, `dig @<passerelle> example.org` pour le DNS, `curl -sI https://example.org` pour la sortie web.

| Depuis | Test | Attendu | Règle |
|---|---|---|---|
| lab-admin | `ssh labadmin@10.90.30.20` | OK | A1 |
| lab-admin | `curl -k https://10.90.10.1` (interface du pare-feu) | OK | A1 |
| lab-win | `curl http://10.90.30.20` | OK | L2 |
| lab-win | `Test-NetConnection 10.90.30.20 -Port 22` | échec | L3 |
| lab-win | `Test-NetConnection 10.90.10.10 -Port 22` | échec | L3 |
| lab-web | `nc -zv -w 3 10.90.10.10 22` | échec | D3 |
| lab-web | `nc -zv -w 3 10.90.20.40 445` | échec | D3 |
| lab-web | `curl -sI https://deb.debian.org` | OK | D4 |
| lab-kali | `nc -zv -w 3 10.90.30.20 22` | OK | K1 |
| lab-kali | `nc -zv -w 3 10.90.20.40 445` | échec | K3 |
| lab-kali | `nc -zv -w 3 10.90.0.1 22` (WAN, hôte) | échec | K3 |
| lab-kali | `curl -k https://10.90.40.1` (interface du pare-feu) | échec | K3 |

## Contre-épreuve

Désactiver K3 dans OPNsense, refaire `nc -zv 10.90.20.40 445` depuis `lab-kali` : la connexion échoue toujours (aucune règle ne l'autorise, la règle par défaut la bloque), mais plus aucune ligne K3 n'apparaît dans le journal. La règle de blocage explicite ne sert donc pas à bloquer : elle sert à **journaliser** et à rendre la politique lisible. Remettre K3 (ou `sudo scripts/reset-lab.sh lab-fw`).

## Fuite au niveau 2

Les VLAN ne protègent que si une VM ne peut pas changer de VLAN elle-même. Sur `lab-kali` :

```bash
sudo ip link add link eth0 name eth0.10 type vlan id 10
sudo ip addr add 10.90.10.99/24 dev eth0.10 && sudo ip link set eth0.10 up
ping -c 3 10.90.10.1
```

Attendu : aucune réponse. Le port de `lab-kali` est un port d'accès (portgroup `vlan40`) : Open vSwitch retire ou refuse les trames déjà étiquetées. Le vérifier avec `ovs-vsctl list port <vnetX>` (`tag=40`, `trunks=[]`).
