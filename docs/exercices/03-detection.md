# Exercice 3 : détecter ce que fait l'attaquant

**Objectif** : relier une action menée depuis `lab-kali` à ce qu'en voient le pare-feu et l'IDS, et la retrouver dans les journaux centralisés sur `lab-admin`.

**Prérequis** : Suricata activé en mode IDS sur DMZ et ATTAQUE, envoi des journaux `filter` et `suricata` vers 10.90.10.10 (voir [opnsense/README.md](../../opnsense/README.md)).

## Déroulé

| Étape | Action sur lab-kali | Ce qu'on cherche sur lab-admin |
|---|---|---|
| 1 | `sudo nmap -sS -T4 10.90.30.20` | alertes de balayage (jeu `emerging-scan`) |
| 2 | `nikto -h http://10.90.30.20` | alertes web, et les requêtes dans `/var/log/nginx/access.log` de `lab-web` |
| 3 | `hydra -l labadmin -P petite-liste.txt ssh://10.90.30.20` | échecs dans `journalctl -u ssh` de `lab-web` (l'accès par mot de passe est désactivé, l'attaque ne peut pas réussir) |
| 4 | `nc -zv 10.90.20.40 445` | ligne de blocage K3 dans le journal du pare-feu |

```bash
# Sur lab-admin
sudo tail -f /var/log/lab/firewall.log
grep -c 'suricata' /var/log/lab/firewall.log
grep 'K3' /var/log/lab/firewall.log | tail
```

## À consigner

Pour chaque étape : l'heure de l'action, l'heure de la première ligne de journal correspondante, la règle ou la signature qui l'a produite, et ce qui n'a **pas** été vu. Ce dernier point est le plus utile : un scan lent (`-T1`) ou une requête web isolée passent souvent sous les seuils.

## Pour aller plus loin

- Ajouter une règle Suricata locale pour le motif de l'étape 2 et mesurer la différence.
- Passer l'IDS en mode IPS (blocage) sur la DMZ et refaire l'étape 1 : le scan doit s'interrompre.
- Envoyer les journaux vers une pile de recherche (Loki, OpenSearch) plutôt qu'un fichier.
