# Private GitHub deployment connection

The optional `ansible/tailscale.yml` playbook installs Tailscale 1.104.4 on the
existing amd64 platform VM from a SHA256-pinned static archive. It installs the
client/daemon, enables `systemd/tailscaled.service` and permits TCP 6443 from
Tailscale IPv4 peers only on the `tailscale0` interface in UFW. It adds no router
forwarding, subnet route, public DNS record or Proxmox management route.

From this repository, with the private inventory and existing SSH identity:

```sh
uv run --locked ansible-playbook -i ansible/inventory.yml ansible/tailscale.yml
```

The playbook does not authenticate the device or require a Tailscale credential
in Ansible variables. Sign in on the VM after configuring the intended tailnet:

```sh
sudo tailscale up --accept-dns=false --accept-routes=false --netfilter-mode=off
sudo tailscale ip -4
```

Netfilter mode must remain off so the explicit UFW rule controls inbound access
instead of automatically installed Tailscale accept rules. Tailscale's own
network policy is also required: the app's CI tag should reach only this VM's
TCP 6443, with no allow-all rule overriding that restriction. The administrator
retains the existing LAN SSH path. No K3s restart or API certificate rotation is
needed: clients can verify the existing `kubernetes` SAN against the cluster CA.

Higayon owns its service account, deployment Role, token Secret and workflow.
Its `docs/GITHUB_DEPLOYMENT.md` documents the `tag:higayon-host` device tag,
restricted `tag:higayon-ci` network grant, GitHub OIDC claim matching and
production GitHub environment values. The host's private Tailscale state remains
under `/var/lib/tailscale`; never commit or copy it into Terraform.

The shared host installation was applied on 2026-12-04. The service is running;
the owner authorized the VM and it joined their tailnet. The restricted
network policy, GitHub federated identity and production environment settings
are configured. An ephemeral CI-tagged peer verified Kubernetes TLS/access and
port restrictions, then was removed. A real hosted promotion is the final
validation step.
