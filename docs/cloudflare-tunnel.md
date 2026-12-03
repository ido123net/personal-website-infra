# Cloudflare Tunnel to the homelab

Traffic follows this path:

```text
Browser HTTPS → Cloudflare → encrypted outbound tunnel → cloudflared → Traefik → app
```

One tunnel serves the root domain and wildcard subdomains. Traefik chooses the
application by hostname. Unknown hostnames return its normal 404 until an app
owns a matching Ingress. Higayon, databases and app Ingress resources stay in
their application repository. No Proxmox management or Kubernetes API endpoint
is published by this connector.

The connector reaches Traefik by cluster DNS, so changing the guest's DHCP
address does not change the tunnel origin. No router forwarding is required.

## Account access

Create a custom API token in Cloudflare under My Profile > API Tokens. Scope
account permissions to your account and zone permissions to `idofrenkel.com`:

- Account: Cloudflare Tunnel > Edit (also called Cloudflare One Connector:
  cloudflared > Write in newer interfaces).
- Zone: Zone > Read, so the helper can find the domain's account and zone.
- Zone: DNS > Edit for the later DNS cutover. The creation helper never writes
  DNS, even when the token has this permission.

Save just the API token in `.secrets/cloudflare-api-token`, mode 0600. It is a
different credential from the tunnel's connector token. Neither goes into
Terraform, Helm values, Git, command-line arguments or chat.

## Create the remotely managed tunnel

From this repository's root:

```sh
uv run --locked python scripts/cloudflare_tunnel.py inspect --domain idofrenkel.com
uv run --locked python scripts/cloudflare_tunnel.py create --domain idofrenkel.com
```

The helper discovers the account through the zone, creates a tunnel named
`personal-homelab` if it does not exist, and configures these routes:

| Hostname | Origin |
|---|---|
| `idofrenkel.com` | `http://traefik.kube-system.svc.cluster.local:80` |
| `*.idofrenkel.com` | Same Traefik service |
| Everything else | `http_status:404` |

It refuses duplicate tunnel names and refuses to overwrite unrelated existing
tunnel configuration. The account-side tunnel is created outside Terraform
because its runtime token must remain outside Terraform state.

Outputs are ignored local files: `.generated/cloudflare-tunnel.json` contains
the public UUID and proposed DNS records; `.secrets/cloudflare-tunnel-token`
contains the private connector token. No DNS records are created or changed.

## Install the connector with Terraform

With a working private kubeconfig and SSH API tunnel, create the runtime Secret
outside Terraform. These commands require kubectl on the operator workstation;
an operator can also send the manifests over SSH to `sudo k3s kubectl` on the VM.

```sh
export KUBECONFIG="$PWD/.secrets/personal-platform.kubeconfig"
kubectl create namespace cloudflare-tunnel --dry-run=client -o yaml |
  kubectl apply --server-side --field-manager=personal-platform-runtime -f -
kubectl -n cloudflare-tunnel create secret generic cloudflared-token \
  --from-file=token=.secrets/cloudflare-tunnel-token --dry-run=client -o yaml |
  kubectl apply --server-side --field-manager=personal-platform-runtime -f -

cp terraform/tunnel/example.tfvars terraform/tunnel/local.tfvars
# Set the private kubeconfig path, domain and PUBLIC tunnel UUID.
terraform -chdir=terraform/tunnel init
terraform -chdir=terraform/tunnel plan -var-file=local.tfvars -out=tunnel.tfplan
terraform -chdir=terraform/tunnel apply tunnel.tfplan
kubectl -n cloudflare-tunnel rollout status deployment/cloudflared --timeout=300s
kubectl -n kube-system rollout status deployment/traefik --timeout=300s
```

This root has its own state. It installs only the local Helm chart and refers
to the existing Secret by name. The image is pinned to cloudflared 2026.11.2
and its registry manifest digest; auto-update is disabled. Readiness checks
that a Cloudflare connection exists. The process runs without root privileges
or a Kubernetes API token, and metrics have no public Service or Ingress.

The chart creates a K3s `HelmChartConfig` to make Traefik's Service a ClusterIP
and trust forwarded headers from the configured pod CIDR (`10.42.0.0/16` by
default), allowing the browser's HTTPS scheme to reach applications behind the
tunnel. It does not enable globally insecure forwarded-header trust. That
trust includes all pods in the configured CIDR, so deploy only trusted workloads.
On clusters with other workloads, restrict ingress to Traefik with a reviewed
NetworkPolicy before relying on this boundary.

The Service setting uses `service.spec.type`, matching the Traefik v40 chart
bundled with the pinned K3s version. Before installation, inspect any existing
`HelmChartConfig` named `traefik`: merge existing customizations deliberately
rather than transferring its ownership blindly.

Cloudflare provides the browser-facing HTTPS certificate. Origins are internal
HTTP services; app Ingress routes for this mode should use Traefik's HTTP entry
point without requesting a Let's Encrypt certificate at the origin. Ensure
browser HTTP is redirected to HTTPS at Cloudflare. Direct-public-IP deployments
can continue using the separate cert-manager/HTTP-01 platform root.

## DNS cutover

First verify Cloudflare reports the connector healthy and test end-to-end
routing. The intended final records are:

| Type | Name | Target | Proxy |
|---|---|---|---|
| CNAME | `@` | `TUNNEL_UUID.cfargotunnel.com` | Proxied |
| CNAME | `*` | Same tunnel hostname | Proxied |

Use the actual UUID from the metadata file. Cloudflare supports the root CNAME
with flattening. Existing specific `higayon`/`grafana` records override the
wildcard; remove or retarget them only as part of a tested cutover. Preserve
unrelated MX/TXT and other service records. The helper and Terraform root only
produce the record plan; neither performs the cutover automatically.

For token rotation, update the Kubernetes Secret out of band and then restart
`deployment/cloudflared`; the process reads its token file when it starts.

Official references: [Kubernetes connector](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/deployment-guides/kubernetes/),
[token-file run option](https://developers.cloudflare.com/tunnel/reference/run-parameters/),
[Traefik forwarded headers](https://doc.traefik.io/traefik/reference/install-configuration/entrypoints/),
[K3s Traefik customization](https://docs.k3s.io/networking/networking-services).
