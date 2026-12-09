# Exercice 1 : reconnaissance depuis le segment d'attaque

**Objectif** : voir ce qu'une machine placée dans le segment ATTAQUE découvre du réseau, et vérifier que cela correspond à la politique (seule la DMZ doit répondre).

**Machines** : `lab-kali` (10.90.40.10), cible `lab-web` (10.90.30.20).

## Déroulé

```bash
# 1. Découverte des hôtes, segment par segment
sudo nmap -sn 10.90.30.0/24          # DMZ : lab-web doit apparaître
sudo nmap -sn 10.90.20.0/24          # LAN : aucun hôte attendu (K3)
sudo nmap -sn 10.90.10.0/24          # ADMIN : aucun hôte attendu (K3)

# 2. Ports et services de la cible
sudo nmap -sS -sV -p- --min-rate 500 10.90.30.20 -oN scan-web.txt

# 3. Le pare-feu lui-même, vu du segment d'attaque
sudo nmap -sS -p 22,53,80,443 10.90.40.1
```

## Résultat attendu

| Vérification | Attendu |
|---|---|
| hôtes vus en DMZ | `lab-web` seul |
| hôtes vus en LAN et ADMIN | aucun |
| ports de `lab-web` | 22 (OpenSSH), 80 (nginx) |
| ports du pare-feu côté ATTAQUE | 53 seul ; ni SSH ni interface web |
| journal du pare-feu | lignes K3 « bloqué » pour les balayages LAN et ADMIN |

## À observer

- Le balayage `-sn` sur LAN ne renvoie rien : ce n'est pas la preuve qu'il n'y a personne, seulement que rien ne répond. On le confirme dans le journal du pare-feu (règle K3).
- Le scan complet de ports génère beaucoup de lignes K1 : c'est la raison pour laquelle seules les règles utiles sont journalisées.
