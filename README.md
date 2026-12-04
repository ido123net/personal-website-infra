# personal-website-infra

Foundation for Ido's personal websites: one small Ubuntu server running K3s, with shared HTTP ingress, automatic TLS, a DNS record plan, and optional encrypted offsite control-plane backups. The current deployment target is the personal Proxmox homelab; AWS remains a separate cloud learning path. Higayon and future applications keep their deployments in their own repositories.

`idofrenkel.com` is registered, with `higayon.idofrenkel.com` planned for Higayon. Start with the [Proxmox homelab guide](terraform/proxmox/README.md) to find the host settings and provision a VM from a pinned Ubuntu image with Terraform. No manually prepared template is required. The bootstrap requires Ubuntu 24.04, at least 2 vCPUs/4 GB RAM and no swap. Public HTTPS additionally requires an internet access design. Offsite backups remain disabled, so no backup bucket is required now. [AWS account and CLI setup](docs/aws.md) documents the alternative cloud path. The historical OVH order failed because of stock and was abandoned; do not apply its root.

## Contents and ownership

| Here | In each application repo |
|---|---|
| Host bootstrap, K3s, Traefik, cert-manager, shared ACME issuers | Deployments, Services, Ingress, migrations, app secrets and databases |
| Root/subdomain DNS record plan | Requested application hostname and certificate reference |
| Kubernetes control-plane backup/restore | PostgreSQL dumps and persistent-volume backups |

Terraform in `terraform/proxmox/` creates the homelab VM; Ansible configures the host; Terraform in `terraform/` installs shared Helm releases in the cluster. These use separate Terraform roots/state files, also separate from Higayon's state. The alternative AWS root lives in `terraform/cloud/aws/`. Terraform does not receive application secrets or buy a domain. `terraform/cloud/ovh` remains historical; do not apply it.

## Local tools and checks

Python 3.12 and `uv` are required. Install Terraform >=1.7, Helm >=3, kubectl and SSH separately. Linux hosts use systemd and apt. macOS is supported as the operator workstation.

```sh
uv sync --locked
uv run python -m unittest discover -s tests -v
uv run ansible-playbook -i ansible/inventory.example.yml ansible/bootstrap.yml --syntax-check
uv run yamllint ansible systemd examples .pre-commit-config.yaml
uv run ruff check .
uv run ruff format --check .
uv run ty check
bash -n scripts/backup-cluster.sh
terraform -chdir=terraform init -backend=false
terraform -chdir=terraform fmt -check -recursive
terraform -chdir=terraform validate
terraform -chdir=terraform test
terraform -chdir=terraform/proxmox init -backend=false
terraform -chdir=terraform/proxmox validate
terraform -chdir=terraform/proxmox test
terraform -chdir=terraform/tunnel init -backend=false
terraform -chdir=terraform/tunnel validate
terraform -chdir=terraform/tunnel test
terraform -chdir=terraform/cloud/ovh init -backend=false
terraform -chdir=terraform/cloud/ovh validate
terraform -chdir=terraform/cloud/ovh test
helm lint terraform/charts/platform --set acmeEmail=ido@example.com
uv run pre-commit install
```

For a reproducible Linux restore drill with all dependencies, run `docker build -f tests/Dockerfile -t personal-infra-restore-check .` followed by `docker run --rm personal-infra-restore-check`.

The restic restore drill runs when `restic` and `sqlite3` are on PATH; otherwise that test explicitly skips. Test fixtures contain no real cluster keys. See [verification](docs/verification.md) for actual checks and limitations.

## 1. Prepare and bootstrap the host

Follow the [Proxmox homelab guide](terraform/proxmox/README.md) first for VM provisioning and inventory generation. The platform also works on an existing dedicated Ubuntu host or the separate AWS path. Confirm its SSH host-key fingerprint against the host console and keep the console available during bootstrap. Do not open Kubernetes API or overlay ports publicly.

The hypervisor's management interface uses separate [home-only trusted HTTPS](docs/proxmox-home-https.md), independent of the website VM and tunnel.

For private GitHub deployments, the optional [Tailscale connection](docs/tailscale-deploy.md) adds access to the VM's Kubernetes API without router forwarding. Application workflow and Kubernetes permissions remain in the application repository.

```sh
# For Proxmox, generate the inventory as described in its guide.
# For an existing host instead:
# cp ansible/inventory.example.yml ansible/inventory.yml
cp ansible/vars.example.yml ansible/local-vars.yml
# Edit the ignored files: actual host/user, SSH public key and your admin CIDR.
# On the homelab, use the SSH client's LAN/VPN source CIDR.
uv run ansible-playbook ansible/bootstrap.yml -e @ansible/local-vars.yml
```

The playbook creates a key-only `platform` sudo user, configures UFW, downloads the pinned K3s binary and verifies its upstream SHA256, installs a systemd service, enables secret encryption, and waits for a ready node. Traefik, CoreDNS, ServiceLB and local-path storage come from K3s. The Kubernetes API remains accessible to internal pods and through an SSH tunnel; public access is denied by UFW. The playbook refuses to enable the firewall unless the current SSH client is inside an allowed administrator CIDR. Only run on a new dedicated host. Existing UFW allow rules are not deleted automatically; when removing an administrator CIDR, remove the obsolete rule with `sudo ufw status numbered` and `sudo ufw delete NUMBER` after confirming access from the replacement network.

The playbook is designed for repeat runs. `--check` is a preview, not a complete first-install test: commands/services that depend on packages or directories not yet installed may not be checkable. It does not provision PostgreSQL or deploy applications.

## 2. Fetch a private kubeconfig and open a tunnel

Verify `ssh platform@YOUR_IP` works before proceeding. The script refuses to overwrite an existing kubeconfig and never prints its keys. For intentional refresh, move the old config to a protected backup first.

```sh
uv run python scripts/fetch_kubeconfig.py platform@YOUR_IP
# Keep this in a separate terminal:
ssh -N -L 127.0.0.1:6445:127.0.0.1:6443 platform@YOUR_IP
# In your working terminal:
export KUBECONFIG="$HOME/.kube/personal-website-infra.yaml"
kubectl --context personal-platform get nodes
```

This is cluster-admin access; the kubeconfig is mode 0600 and stays outside Git. No Kubernetes dashboard or publicly accessible admin endpoint is installed.

## 3. Choose public access

For the homelab, follow [Cloudflare Tunnel setup](docs/cloudflare-tunnel.md).
The tunnel connects to Traefik over the cluster network and works with the
guest's DHCP address, without router forwarding. The independent
`terraform/tunnel/` root installs the connector from an existing Kubernetes
Secret. Cloudflare handles browser-facing TLS; the two-record DNS plan uses
proxied apex and wildcard CNAMEs. Unknown application hostnames return 404.
This path does not require the public IPv4/HTTP-01 steps below.

For a directly reachable public host, install the shared HTTPS components:

```sh
cp terraform/example.tfvars terraform/local.tfvars
# Edit domain, public IPv4 and ACME email. The domain must already be yours.
terraform -chdir=terraform init
terraform -chdir=terraform plan -var-file=local.tfvars -out=platform.tfplan
terraform -chdir=terraform apply platform.tfplan
terraform -chdir=terraform output -json dns_records
```

Terraform reads the private kubeconfig through `kubeconfig_path` and `kube_context`, installs pinned cert-manager, then creates `letsencrypt-staging` and `letsencrypt-production` ClusterIssuers. HTTP-01 uses Traefik. The local issuer chart is a separate release so a first plan does not need CRDs already installed. ACME account keys are generated inside Kubernetes, not passed to Terraform.

Add the output A records to your chosen DNS provider (DNS-only while checking HTTP-01). The output is a **plan**, not live DNS automation. Preserve unrelated MX/TXT records. Only create AAAA records once IPv6 reaches this server correctly. A wildcard DNS record or certificate is not needed initially; add explicit subdomains as applications arrive.

The domain registration is paid once per year. Each application's subdomain points to the same IPv4; Traefik routes by hostname. HTTPS certificates are requested by application-owned Ingress annotations or Certificate resources. Port 80 must remain reachable for HTTP-01 renewals.

## 4. Deploy Higayon from its own repo

After configuring PostgreSQL and the application runtime secret, use Higayon's existing deployment with:

```hcl
kubeconfig          = "~/.kube/personal-website-infra.yaml"
context             = "personal-platform"
hostname            = "higayon.idofrenkel.com"
ingress_class       = "traefik"
runtime_secret_name = "higayon-runtime"
tls_secret_name     = "higayon-tls"
```

Higayon currently expects an existing PostgreSQL connection; its application repo should own any dedicated in-cluster PostgreSQL deployment and its data backup. It is not created here. Create a Certificate named `higayon-tls` in namespace `higayon` with `issuerRef.name: letsencrypt-production`, `issuerRef.kind: ClusterIssuer`, and `dnsNames: [higayon.YOUR_DOMAIN]`, or add the cert-manager issuer annotation to the application Ingress. Test certificate issuance with the staging issuer first; staging certificates are intentionally untrusted. Configure the production Google OAuth client with `https://higayon.YOUR_DOMAIN/accounts/google/login/callback/`.

## 5. Enable offsite backups (optional)

Backups are **disabled until configured**. Create an external S3-compatible bucket and a scoped access key with read/write/list/delete permissions for the dedicated restic prefix. Keep its credentials and a separate random restic password in protected files outside this repo. See [backup.env example](examples/backup.env.example); use `RESTIC_PASSWORD_FILE=/etc/personal-infra/restic-password` for the remote host.

Set these fields in ignored `ansible/local-vars.yml`, then rerun the playbook:

```yaml
backups_enabled: true
backup_env_file: /absolute/protected/path/backup.env
backup_password_file: /absolute/protected/path/restic-password
```

Initialize the repository once on the VPS, then test the service:

```sh
sudo systemd-run --wait --pipe --property=EnvironmentFile=/etc/personal-infra/backup.env /usr/bin/restic init
sudo systemctl start personal-cluster-backup.service
sudo journalctl -u personal-cluster-backup.service --since today
sudo systemctl list-timers personal-cluster-backup.timer
```

The daily timer snapshots SQLite through its backup API and includes the K3s token, node-password identity, encryption configuration, server config and version, then uploads them with restic's encryption. It does **not** back up application PostgreSQL or local-path volumes. Keep the restic password outside both the server and backup bucket so a lost host can be recovered. Review [operations and restore](docs/operations.md) before relying on the backup.

## Limits and cost

This is a single-node personal cluster. A node failure or upgrade takes applications offline; local persistent volumes do not survive host loss without application backups. K3s itself has no license fee and the bundled ingress uses the node's ports, avoiding a separately billed cloud load balancer. Budget from the selected VPS, domain renewal, and actual backup storage; no provider price is encoded here. Heavy monitoring/GitLab workloads or high availability require more resources and a new capacity plan.

Versions and sources: K3s `v1.36.6+k3s1`, cert-manager `v1.21.3`, Helm Terraform provider `3.3.x` locked in `.terraform.lock.hcl`. Read the official [K3s configuration](https://docs.k3s.io/installation/configuration), [backup/restore](https://docs.k3s.io/datastore/backup-restore), [networking](https://docs.k3s.io/networking/networking-services), [cert-manager Helm installation](https://cert-manager.io/docs/installation/helm/), and [restic repositories](https://restic.readthedocs.io/en/stable/030_preparing_a_new_repo.html).

## Higayon monitoring

Deploy the Higayon application module first. It owns the metrics service, dashboard
ConfigMap, and existing Google runtime Secret in the `higayon` namespace.
For the homelab, use the independent `terraform/monitoring` root. Copy
`example.tfvars` to an ignored private tfvars file and set the kubeconfig path,
hostname and owner email. This root installs monitoring without installing the
public-IP/ACME platform configuration. The Helm release mounts the app's two
dashboards and references only the two Google OAuth keys in `higayon-runtime`.
Create the separate `grafana-runtime` Kubernetes Secret with a stable random
`secret_key` before applying; keep its value outside Terraform and Git. The live
homelab's private key file is `.secrets/grafana-secret-key` (mode 600).

With the SSH API tunnel running:

```bash
terraform -chdir=terraform/monitoring init
terraform -chdir=terraform/monitoring plan -var-file=local.tfvars -out=local.tfplan
terraform -chdir=terraform/monitoring apply local.tfplan
```

Do not enable monitoring in both Terraform roots: they would manage the same
Helm release. The older shared-platform root retains its optional
`monitoring_enabled` configuration for deployments using public-IP ingress.

Prometheus discovers app pods by DNS every 15 seconds. It scrapes every 15 seconds
and retains up to 14 days or 2 GiB of persisted blocks, whichever comes first.
Its 4 GiB volume leaves room for the write-ahead log and compaction. The homelab
also gives Grafana a 1 GiB persistent volume for its database and settings.
Provisioned dashboards come from the app ConfigMap. Both images are pinned by
version and digest in the chart values. These local volumes need backups to
survive loss of the VM or its host.

With the kubeconfig tunnel running, use
`kubectl -n higayon port-forward svc/grafana 3300:3000` and open
[the private Grafana preview](http://localhost:3300). Add
`http://localhost:3300/login/google` and `https://grafana.idofrenkel.com/login/google`
to the OAuth client's authorized redirect URIs. Verify owner access to both
dashboards and sign-in denial in a separate browser profile using a second Google
account. Google authentication validates signed ID tokens and uses PKCE. Strict
role mapping grants Admin only to the configured verified email; no basic login
or anonymous access is enabled.

For Cloudflare Tunnel, set `public_ingress = true` and
`ingress_tls_enabled = false` in the standalone monitoring root and apply.
Cloudflare provides public HTTPS; the existing wildcard CNAME already routes
`grafana.idofrenkel.com` to the tunnel. No additional DNS record is needed.
Keep the Higayon callback in the same OAuth client when adding Grafana's callback.
Prometheus and the metrics service have no ingress. Full account sign-in and
second-account denial still require browser verification after deployment.
