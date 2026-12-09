# Adresse fixe dans le VLAN de la machine ; passerelle et DNS = OPNsense (.1 du segment).
version: 2
ethernets:
  primary:
    match:
      name: "en*"
    addresses: [@IP@/24]
    routes:
      - to: default
        via: @GATEWAY@
    nameservers:
      addresses: [@GATEWAY@]
