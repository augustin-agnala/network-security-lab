#cloud-config
# Modèle rendu par scripts/create-vms.sh (variables @NOM@). Accès par clé SSH uniquement.
hostname: @HOSTNAME@
fqdn: @HOSTNAME@.lab.example
manage_etc_hosts: true
timezone: Europe/Paris
users:
  - name: labadmin
    groups: [sudo]
    shell: /bin/bash
    sudo: "ALL=(ALL) NOPASSWD:ALL"
    lock_passwd: true
    ssh_authorized_keys:
      - @SSH_PUBKEY@
ssh_pwauth: false
disable_root: true
package_update: true
packages: [@PACKAGES@]
@EXTRA@
