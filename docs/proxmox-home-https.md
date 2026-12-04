# Home-only Proxmox HTTPS

The management interface uses `https://proxmox.idofrenkel.com:8006` on the home
network. It connects directly to the hypervisor, independently of the website
VM, K3s, Traefik and Cloudflare Tunnel.

## DNS and certificates

An explicit **DNS-only A record** for `proxmox.idofrenkel.com` points to the
hypervisor's private LAN address. It overrides the website wildcard record.
Cloudflare proxying is disabled for this record. Public DNS can reveal the
hostname and private address; publishing this DNS answer does not create an
internet route to the home network. This setup adds no router port forwarding
or tunnel route to Proxmox. Keep the LAN address stable.

Proxmox's native ACME integration obtains a Let's Encrypt certificate using
Cloudflare **DNS-01** verification. It temporarily creates and removes the
`_acme-challenge.proxmox.idofrenkel.com` TXT record. Public access to port 80 or
8006 is not needed for validation or renewal.

The node uses ACME account `personal-home` and DNS plugin
`personal-cloudflare`, restricted to this node and the existing DNS zone. The
Cloudflare API token is stored in Proxmox's protected ACME plugin configuration,
outside Terraform and Git. Rotating that token also requires updating the
plugin before its next renewal.

The browser certificate is installed in the supported custom-certificate paths
under `/etc/pve/local/pveproxy-ssl.*`. The internal Proxmox cluster CA and
`pve-ssl.*` certificates remain managed by Proxmox. The native
`pve-daily-update.timer` invokes the daily update service, which renews the ACME
certificate when it enters its renewal window. This needs working internet
access and valid DNS API credentials. It does not depend on the website VM.

## Operator access

Use the hostname and port 8006 in browser bookmarks and API clients. The public
certificate validates this DNS name. Configure the VM provider endpoint with
that hostname and use the workstation's standard system CA trust:

```sh
export PROXMOX_VE_ENDPOINT='https://proxmox.idofrenkel.com:8006/'
# Load PROXMOX_VE_API_TOKEN privately, as described in proxmox-access.md.
# Remove any earlier SSL_CERT_FILE override that trusts only the cluster CA,
# or point it to the workstation's complete system CA bundle.
terraform -chdir=terraform/proxmox plan -var-file=local.tfvars
```

The dedicated API user's permissions did not change. Its existing token can
continue managing the VM. Certificate bootstrap required root access because
ACME plugin management needs privileges the VM provisioning token lacks. The
owner supplied a console SSH fingerprint before temporary SSH access was used.
That temporary key was removed after verification, and a fresh authentication
attempt confirmed its access was revoked.

Root-console inspection commands (do not share the ACME plugin configuration,
which contains DNS credentials):

```sh
pvenode cert info
pvenode config get
systemctl is-active pve-daily-update.timer
systemctl list-timers pve-daily-update.timer
```

If a device cannot resolve the hostname to the private address, check its DNS
cache and whether its resolver filters private addresses in public DNS answers.
A local DNS override can provide the same mapping if such filtering is enabled.

References: [Proxmox certificate management](https://pve.proxmox.com/pve-docs/chapter-sysadmin.html#sysadmin_certificate_management)
and [Cloudflare DNS plugin](https://github.com/acmesh-official/acme.sh/wiki/dnsapi#dns_cf).
