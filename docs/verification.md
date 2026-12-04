# Local and homelab verification

## Proxmox platform — 2026-12-03

- Terraform 1.13.5 and Helm 4.3.2 were verified against their published SHA256
  checksums. Proxmox provider 0.123.1 is pinned and locked.
- The owner's public Proxmox CA matches the SHA256 fingerprint supplied from
  the host console. Verified HTTPS API authentication inspected node, storage,
  bridge, capacity and effective provisioning permissions.
- Terraform downloaded the dated Ubuntu 24.04 image with its pinned SHA256 and
  created VM 201: 2 vCPUs, 4096 MiB RAM, 40 GiB root disk, DHCP on the LAN
  bridge, and automatic startup. The guest is running. The owner identified
  its DHCP address using its known MAC. Private host details stay in ignored
  local configuration.
- SSH works with the dedicated ignored key. Its host key was pinned on first
  use at the owner-confirmed address; independent console fingerprint
  comparison was not completed. Subsequent SSH uses strict key checking.
- Cloud-init completed. The guest has Ubuntu 24.04 amd64, no swap and working
  sudo. With explicit user approval, Ansible bootstrap completed with 35
  successful tasks, 22 changes, 3 expected skips and no failures/unreachable
  hosts. K3s v1.36.6+k3s1 is active and the node is Ready.
- Traefik, CoreDNS, metrics-server and local-path storage are healthy. UFW
  restricts SSH to the observed administrator source and permits cluster
  networking. Backups remain disabled. The cluster-admin kubeconfig is private
  and the operator API connection uses a loopback-only SSH tunnel.

## Cloudflare Tunnel — 2026-12-03

- Created the remotely managed `personal-homelab` tunnel after the user supplied
  an account API token. Runtime tokens are saved privately and never passed
  to Terraform. The helper refuses unrelated existing tunnel configuration
  and itself performs no DNS changes.
- Installed the connector through the independent `terraform/tunnel/` root.
  The Cloudflare API reports it healthy, and its pod is Ready with no restarts.
  cloudflared 2026.11.2 is pinned by registry manifest digest, runs without
  root or a Kubernetes API token, and reads an existing runtime Secret file.
- The K3s HelmChartConfig was accepted by the live API and reconciled by K3s.
  Traefik is now ClusterIP and trusts HTTPS headers from the internal pod
  network. Browser HTTPS terminates at Cloudflare and reaches internal HTTP
  Ingress routes. Public application checks below verify this path works.
- The zone currently has proxied apex and wildcard CNAMEs pointing to the
  tunnel; the old specific Higayon/Grafana address records are absent. These
  DNS changes were already present at the final inspection, so the guarded
  cutover command made no further changes. The owner confirmed they deleted
  the mail MX records intentionally. The existing TXT records were left alone.
- A temporary probe hostname and Kubernetes workload were created and removed.
  Its initial public test reached the old parking destination. After the final
  DNS configuration was observed, the real Higayon HTTPS checks succeeded
  using both Cloudflare DNS results and the workstation's normal resolver.

## Higayon deployment — 2026-12-03

Higayon is deployed from its own repository, with separate homelab state. Its
v0.1.1 image digest and commit match successful GitHub release metadata.
Terraform created six namespace/configuration/service/Ingress resources. The
app now supports upstream TLS termination while retaining ingress TLS as its
existing default. Runtime application and database secrets remain outside
Terraform and Git.

A fresh PostgreSQL 17 StatefulSet is Ready, with a bound 10 GiB local-path PVC.
The explicit migration Job completed before the Higayon Deployment was applied.
The app is Ready and has no restarts. No old data was imported and no AWS login,
database access or resource changes occurred.

Live checks:

- Public `/health/live/` and `/health/ready/`: HTTP 200, including database
  readiness through the public Cloudflare Tunnel path.
- Public `/login/`: HTTP 200 with the Hebrew login page.
- Anonymous public `/api/v1/puzzles/`: HTTP 401.
- Google credentials were supplied privately, updated in the existing runtime
  Secret and loaded by a successful rolling restart. Non-Google runtime fields
  were compared and preserved. The public login form includes CSRF protection
  and its POST redirects to Google with OAuth state, the configured client ID
  and the correct public HTTPS callback. A full Google account exchange remains
  untested; no credentials or OAuth state were displayed.

## Homelab monitoring — 2026-12-03

The independent `terraform/monitoring` root installed the `personal-monitoring`
Helm release into the existing `higayon` namespace. Grafana 13.3.1 and Prometheus
3.16.0 are pinned by image digest. The initial private deployment was checked
before enabling the Grafana Ingress through the existing Cloudflare Tunnel.
No DNS records, cloud resources or AWS data were accessed or changed for this
deployment. A final Terraform plan reports no changes.

Grafana uses a bound 1 GiB local PVC and an existing dedicated encryption-key
Secret, generated privately outside Terraform. Prometheus uses a bound 4 GiB
local PVC. Both pods are Ready with zero restarts. The application's existing
metrics Service initially returned connection refused: its optional listener
was disabled. The app repository's ConfigMap now enables `METRICS_PORT=9091`,
and Higayon rolled out successfully. Prometheus reports its Higayon target up
with no scrape error. These dashboards monitor Higayon; host/node monitoring
and alert delivery are not installed.

Live checks:

- `https://grafana.idofrenkel.com/api/health`: HTTP 200, database `ok`.
- Anonymous `/api/search`: HTTP 401.
- `/login/google`: HTTP 302 to Google with matching configured client ID,
  public HTTPS callback `/login/google`, OAuth state and S256 PKCE.
- Higayon Usage and Higayon Health dashboards are supplied by the app's ConfigMap;
  Grafana logs confirm completed dashboard provisioning without error-level lines.
- Higayon public database readiness remains HTTP 200 after enabling metrics.

Role-expression tests cover the verified owner, other identities, unverified
email and missing claims. Strict role mapping denies every identity except the
configured verified Google email. Basic/anonymous login are disabled and Google
ID-token signature validation is enabled. Full owner sign-in and second-account
denial have not been tested in a browser; callback generation alone does not
prove Google account authorization completes.

## Home-only Proxmox HTTPS — 2026-12-03

The owner selected LAN-only management at
`https://proxmox.idofrenkel.com:8006`. An explicit unproxied A record points to
the private hypervisor address and overrides the website wildcard. Cloudflare
and Google DNS, plus the workstation resolver, return the private address.
No Proxmox route to the hypervisor was added to Cloudflare Tunnel, and no router
port forwarding was configured.

The owner supplied the hypervisor's SSH fingerprint from its root console;
the scanned ED25519 key matched before it was pinned. Temporary key-based root
access was restricted to the workstation's LAN source, with a two-hour expiry.
After verification, its single temporary key entry was removed while preserving
all other entries. A new SSH attempt confirms that key no longer authenticates
to the hypervisor.
The existing VM provisioning token's privileges were left unchanged.

Proxmox's native ACME account `personal-home` and Cloudflare DNS plugin
`personal-cloudflare` issued the Let's Encrypt certificate. The supported
custom pveproxy certificate is valid for the management hostname and expires
2027-03-03. System CA and hostname verification pass with TLS 1.3; the actual
login page returns HTTP 200. The internal cluster CA/certificate were preserved.
The existing API token authenticates successfully over the new hostname, and a
Proxmox Terraform refresh/plan through that endpoint reports no changes.

The DNS verification token is stored in Proxmox's protected plugin file outside
Terraform and Git. Native node ACME settings, certificate installation and the
daily renewal timer were checked. The certificate's renewal workflow is
configured; a future scheduled renewal has not yet occurred. The validation
TXT record was removed after successful issuance. Higayon and Grafana public
HTTPS health checks still pass after the management certificate change.

## Local checks

- All 22 mocked infrastructure Terraform tests pass: shared platform (5),
  Proxmox (11), tunnel (3), monitoring (3). All four roots validate and formatting passes.
- All three Helm charts lint/render; the connector manifests also passed a
  live server-side dry run before installation. The actual installed Traefik
  chart was inspected to verify its Service and forwarded-header value keys.
- Infrastructure Python suite: 13 pass, one restic restore drill skips because
  required system tools are absent. Tests cover private files, firewall source
  checks, secret handling, no DNS writes in tunnel creation, preservation of
  existing routes, retries, rendered connector configuration, strict Grafana
  role mapping, tunnel versus origin TLS, secret references and persistent storage.
- Ansible syntax, YAML lint, Bash syntax, Ruff, Ruff formatting and ty pass.
- Higayon: two mocked Terraform ingress tests pass, validation/formatting pass,
  and its SQLite suite runs 22 tests with one PostgreSQL-locking-specific test
  skipped. Ruff and ty pass. This turn did not run browser or real OAuth tests.

Remaining limitations: a real Google account sign-in, database backup/restore
verification and homelab CI promotion are still pending. The guest remains a
single physical-host dependency; local persistent volumes do not cover VM or
host loss.

## Earlier verification — 2026-11-16

Completed without provisioning paid resources or modifying live DNS:

- OVH VPS provisioning: provider 2.25.0 initialized, validated and locked for macOS arm64 and Linux amd64/arm64. All 4 mocked Terraform tests pass: monthly pricing selection when annual prices come first, Ubuntu/datacenter and required-option configuration, refusal when monthly pricing is absent, and invalid datacenter/API endpoint rejection. Tests only plan; they do not order or pay for a VPS. Public EU catalog inspection confirmed the selected plan and required option codes.
- Authenticated planning against the Canadian API succeeds with exactly one VPS creation: GRA (Gravelines, France), Ubuntu 24.04, VPS-1 2027, P1M/default billing and the three required options. A separate temporary shopping cart with this exact configuration passed GET checkout: USD 5.85 list price minus USD 0.50 standard-backup promotion = USD 5.35 total, with USD 0.00 tax returned for this account at quote time. One registered payment method was found. The plan, private log and checkout quote stay in ignored local files.
- After the owner authorized applying that quote, Terraform attempted checkout. OVH rejected POST checkout with HTTP 400: `Sorry we are out of stock in region GRA.` The provider did not reach order payment; no managed VPS is recorded in state. A subsequent public `/vps/order/rule/datacenter` query for the account's subsidiary reports VPS-1 2027 out of stock across European locations. No alternative plan/provider was purchased and no remote bootstrap ran. Generate a fresh plan and recheck stock/pricing before retrying; successful GET checkout does not reserve capacity. The post-creation IP/inventory handoff remains untested.
- Terraform 1.13.5: initialization, formatting and validation pass. Helm provider 3.3.0 is locked with macOS arm64 and Linux amd64/arm64 checksums.
- All 5 Terraform tests pass with a mocked Helm provider. They verify DNS/application outputs and rejection of invalid domains, addresses, wildcard labels and ACME emails.
- A real Terraform plan against the temporary local cluster succeeds with the expected two Helm releases and no destroy actions (detailed exit code 2 means changes are planned). It was not applied.
- A temporary privileged Docker container ran K3s v1.36.6+k3s1. The node became Ready and bundled CoreDNS, Traefik, local-path storage and ServiceLB became healthy.
- cert-manager v1.21.3 installed successfully in that temporary cluster using Helm 4.3.2. Both rendered ClusterIssuers passed server-side dry-run validation with its CRDs and webhook. The issuers were not persisted, so no public ACME account or certificate was requested. The temporary cluster was stopped after checks.
- Helm lint of the local issuer chart passes; only the optional chart-icon recommendation remains.
- All 4 Python tests pass in the Linux verification image. These cover kubeconfig identity/endpoint rewriting, mode-0600 writes and refusal to overwrite files/symlinks, SSH firewall source preflight, and an actual SQLite + encrypted restic backup/restore of fixture data. The restore drill also checks token, node-password identity and encryption-config preservation, and plaintext staging cleanup after a failed destination. Host macOS runs explicitly skip the restic drill when restic/flock are absent; the Linux run executes it.
- Ansible 2.21.6 syntax validation passes with the example inventory. YAML lint, Bash syntax, Ruff, Ruff format and ty pass. All configured pre-commit hooks pass.
- After the YAML literal-block fix and OVH addition, the host Python run passes 4 tests, including generated system-configuration directive boundaries; the existing restic drill explicitly skips because the macOS workstation lacks its Linux tools. Both Terraform roots pass (9 tests total). No Python, Ansible or backup behavior was changed for the OVH integration.

Not tested: SSH/bootstrap against an actual Ubuntu VPS, real UFW rules on a remote host, a full disaster recovery from real cluster state, an external S3-compatible bucket, public DNS or real Let's Encrypt issuance. Supply a VPS, confirmed SSH fingerprint/key, admin source CIDRs, an owned domain, ACME email and optional protected backup credentials before using those flows. Application PostgreSQL/data backups remain the application repo's responsibility.
