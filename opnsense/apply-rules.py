#!/usr/bin/env python3
"""apply-rules.py : applique rules.yaml sur OPNsense par son API REST (idempotent).

Étapes :
  1. VLAN (option --vlans) : crée les sous-interfaces manquantes sur la carte trunk ;
  2. alias : crée ou met à jour les alias réseau et port ;
  3. règles : crée ou met à jour chaque règle (repérée par son identifiant dans la description) ;
  4. application avec point de retour : OPNsense annule seul les changements au bout de
     60 s si on ne confirme pas. Le script confirme seulement si le pare-feu répond encore.

Identifiants de l'API : variables OPNSENSE_KEY / OPNSENSE_SECRET, ou fichier
~/.config/lab/opnsense-api (deux lignes key=... et secret=..., chmod 600).
Certificat : le pare-feu du lab est auto-signé ; passer --ca <fichier.pem> (ou --insecure).

Exemples :
  ./apply-rules.py --url https://10.90.10.1 --ca fw-ca.pem --dry-run
  ./apply-rules.py --url https://10.90.10.1 --ca fw-ca.pem --vlans
"""

import argparse
import base64
import json
import os
import ssl
import sys
import time
import urllib.error
import urllib.request

try:
    import yaml
except ImportError:  # pragma: no cover
    sys.exit("module PyYAML manquant : pip install pyyaml")

HERE = os.path.dirname(os.path.abspath(__file__))


class Api:
    def __init__(self, url: str, key: str, secret: str, ctx: ssl.SSLContext, dry: bool):
        self.url = url.rstrip("/")
        self.auth = "Basic " + base64.b64encode(f"{key}:{secret}".encode()).decode()
        self.ctx = ctx
        self.dry = dry

    def call(self, path: str, payload=None, write: bool = False):
        if write and self.dry:
            print(f"    (simulation) POST {path} {json.dumps(payload or {}, ensure_ascii=False)}")
            return {"result": "simulation", "uuid": "simulation", "revision": "simulation"}
        data = None if payload is None else json.dumps(payload).encode()
        req = urllib.request.Request(self.url + "/api/" + path, data=data, method="POST" if data or write else "GET")
        req.add_header("Authorization", self.auth)
        if data is not None:
            req.add_header("Content-Type", "application/json")
        with urllib.request.urlopen(req, context=self.ctx, timeout=20) as resp:
            return json.load(resp)

    def search(self, path: str) -> list:
        return self.call(path, {"current": 1, "rowCount": -1, "searchPhrase": ""}).get("rows", [])


def credentials() -> tuple:
    key, secret = os.environ.get("OPNSENSE_KEY"), os.environ.get("OPNSENSE_SECRET")
    path = os.path.expanduser("~/.config/lab/opnsense-api")
    if not (key and secret) and os.path.exists(path):
        vals = dict(line.strip().split("=", 1) for line in open(path) if "=" in line)
        key, secret = vals.get("key"), vals.get("secret")
    if not (key and secret):
        sys.exit("identifiants API absents (OPNSENSE_KEY / OPNSENSE_SECRET ou ~/.config/lab/opnsense-api)")
    return key, secret


def ensure_vlans(api: Api, vlans: list) -> None:
    existing = {(r.get("if"), str(r.get("tag"))) for r in api.search("interfaces/vlan_settings/searchItem")}
    changed = False
    for v in vlans:
        if (v["parent"], str(v["tag"])) in existing:
            print(f"VLAN {v['tag']} ({v['descr']}) déjà présent")
            continue
        print(f"VLAN {v['tag']} ({v['descr']}) : création sur {v['parent']}")
        api.call("interfaces/vlan_settings/addItem",
                 {"vlan": {"if": v["parent"], "tag": str(v["tag"]), "pcp": "0", "descr": v["descr"]}}, write=True)
        changed = True
    if changed:
        api.call("interfaces/vlan_settings/reconfigure", {}, write=True)
        print("VLAN créés : les assigner dans Interfaces > Assignations (voir README), puis relancer sans --vlans")


def ensure_aliases(api: Api, aliases: list) -> None:
    current = {r["name"]: r for r in api.search("firewall/alias/searchItem")}
    for a in aliases:
        body = {"alias": {"enabled": "1", "name": a["name"], "type": a["type"],
                          "content": "\n".join(a["content"]), "description": "lab"}}
        if a["name"] in current:
            print(f"alias {a['name']} : mise à jour")
            api.call(f"firewall/alias/setItem/{current[a['name']]['uuid']}", body, write=True)
        else:
            print(f"alias {a['name']} : création")
            api.call("firewall/alias/addItem", body, write=True)
    api.call("firewall/alias/reconfigure", {}, write=True)


def rule_body(r: dict, ifmap: dict, seq: int) -> dict:
    return {"rule": {
        "enabled": "1",
        "sequence": str(seq),
        "action": r["action"],
        "quick": "1",
        "interface": ifmap[r["iface"]],
        "direction": "in",
        "ipprotocol": "inet",
        "protocol": "any" if r["proto"] == "any" else r["proto"],
        "source_net": r["src"],
        "destination_net": r["dst"],
        "destination_port": r.get("dport", ""),
        "log": "1" if r.get("log") else "0",
        "description": f"[{r['id']}] {r['descr']}",
    }}


def ensure_rules(api: Api, rules: list, ifmap: dict) -> None:
    current = {}
    for row in api.search("firewall/filter/searchRule"):
        descr = row.get("description", "")
        if descr.startswith("[") and "]" in descr:
            current[descr[1:descr.index("]")]] = row["uuid"]
    for seq, r in enumerate(rules, start=1):
        body = rule_body(r, ifmap, seq * 10)
        if r["id"] in current:
            print(f"règle {r['id']} : mise à jour ({r['descr']})")
            api.call(f"firewall/filter/setRule/{current[r['id']]}", body, write=True)
        else:
            print(f"règle {r['id']} : création ({r['descr']})")
            api.call("firewall/filter/addRule", body, write=True)


def apply_with_rollback(api: Api) -> None:
    rev = api.call("firewall/filter/savepoint", {}, write=True)["revision"]
    api.call(f"firewall/filter/apply/{rev}", {}, write=True)
    if api.dry:
        return
    print("règles appliquées ; vérification que le pare-feu répond encore...")
    time.sleep(5)
    try:
        api.search("firewall/filter/searchRule")
    except (urllib.error.URLError, TimeoutError):
        print("le pare-feu ne répond plus : pas de confirmation, retour automatique sous 60 s", file=sys.stderr)
        sys.exit(1)
    api.call(f"firewall/filter/cancelRollback/{rev}", {}, write=True)
    print("confirmé : changements conservés")


def main() -> int:
    p = argparse.ArgumentParser(description="Applique opnsense/rules.yaml par l'API OPNsense")
    p.add_argument("--url", required=True, help="ex. https://10.90.10.1")
    p.add_argument("--rules", default=os.path.join(HERE, "rules.yaml"))
    p.add_argument("--ca", help="certificat de l'autorité du pare-feu (PEM)")
    p.add_argument("--insecure", action="store_true", help="ne pas vérifier le certificat (lab seulement)")
    p.add_argument("--vlans", action="store_true", help="créer d'abord les VLAN manquants")
    p.add_argument("--dry-run", action="store_true", help="lire l'état, n'écrire rien")
    args = p.parse_args()

    conf = yaml.safe_load(open(args.rules))
    if args.insecure:
        ctx = ssl._create_unverified_context()  # noqa: S323 (pare-feu de lab auto-signé)
    else:
        ctx = ssl.create_default_context(cafile=args.ca)
    api = Api(args.url, *credentials(), ctx, args.dry_run)

    if args.vlans:
        ensure_vlans(api, conf["vlans"])
        return 0
    ensure_aliases(api, conf["aliases"])
    ensure_rules(api, conf["rules"], conf["interfaces"])
    apply_with_rollback(api)
    return 0


if __name__ == "__main__":
    sys.exit(main())
