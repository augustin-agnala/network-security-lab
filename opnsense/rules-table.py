#!/usr/bin/env python3
"""rules-table.py : produit le tableau Markdown des règles à partir de rules.yaml.
Usage : ./rules-table.py > ../docs/regles-pare-feu-tableau.md (ou copier dans la doc)."""

import os
import sys

import yaml

HERE = os.path.dirname(os.path.abspath(__file__))
conf = yaml.safe_load(open(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "rules.yaml")))
ACTIONS = {"pass": "autoriser", "block": "bloquer", "reject": "rejeter"}

print("| N° | Interface | Action | Proto | Source | Destination | Port | Journal | Rôle |")
print("|---|---|---|---|---|---|---|---|---|")
for r in conf["rules"]:
    print(f"| {r['id']} | {r['iface']} | {ACTIONS[r['action']]} | {r['proto']} | {r['src']} | "
          f"{r['dst']} | {r.get('dport', 'tous')} | {'oui' if r.get('log') else 'non'} | {r['descr']} |")
