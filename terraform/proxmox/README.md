# Proxmox homelab host

This independent Terraform root creates one Ubuntu VM for the existing K3s
platform. By default it downloads and imports an official Ubuntu 24.04 cloud
image. Alternatively it can fully clone an existing template on the same
node. It does not modify Proxmox networking, install K3s, deploy applications,
or publish DNS. Its state is separate from `terraform/` and the cloud roots.

The provider is pinned to `bpg/proxmox` 0.123.1. Its
[requirements and authentication documentation](https://github.com/bpg/terraform-provider-proxmox/blob/v0.123.1/docs/index.md)
targets PVE 9.x; PVE 8.x has limitations. Check the installed version before
planning. Terraform >=1.7 is required.

## Find your homelab settings

Open `https://10.0.0.200:8006` from your home network. That address belongs to
Proxmox itself; the website VM needs a separate unused address.

| Setting | Where to find it |
|---|---|
| PVE version | Select the node in the left tree, then Summary |
| `node_name` | The node's name under Datacenter in the left tree |
| `datastore_id` | Node > Disks and Datacenter > Storage; choose storage supporting Disk image and CloudInit disks, often `local-lvm` |
| `image_datastore_id` | Directory storage with Import content enabled, usually `local`; used only without an existing template |
| `bridge` | Node > System > Network; the bridge attached to your LAN, often `vmbr0` |
| VM address/prefix and gateway | Use `ipv4_address = "dhcp"` to start without inspecting or changing the router; static addressing requires a reserved address and the actual gateway |

Automatic addressing (`dhcp`) is the default. The router assigns the guest's
address and gateway, so checking its DHCP pool is not a prerequisite. With the
guest agent disabled, Terraform cannot discover that address and omits the
`server_ipv4` and `ansible_inventory` outputs in DHCP mode. Read the guest's
address from the cloud-init network table in its boot console, or identify it
in the router's connected-device list using the `vm_mac_address` output.
If needed, open the console before a guest reboot to capture the boot output.
Create the ignored Ansible inventory using that address, as described below.

Do not assume `10.0.0.0/24` or gateway `10.0.0.1` just from the management IP.
Use the actual router settings. The VM subnet must not overlap K3s's default
pod/service networks `10.42.0.0/16` and `10.43.0.0/16`.
Keep ports 8006, 22 and 6443 private. Run Terraform/Ansible on a workstation
that can reach the home LAN, directly or over a private VPN.

## Choose the Ubuntu source

The default needs no template. Terraform downloads the Ubuntu 24.04 amd64
cloud image from Canonical's dated `release-20261017` directory to the image
datastore and imports it as the guest root disk. The URL and SHA256 are pinned
in `main.tf`, reviewed against Canonical's
[SHA256SUMS](https://cloud-images.ubuntu.com/releases/noble/release-20261017/SHA256SUMS).
The actual image will be checked by Proxmox at download time. The image has
not yet been downloaded to the host. Unmanaged files are not overwritten.

This API flow requires PVE support for Import content, available in the
inspected PVE 9.3 host. It needs API credentials but no hypervisor SSH access.
Image downloads require node-level `Sys.Modify` as documented by the provider;
see the [permission commands](../../docs/proxmox-access.md#grant-provisioning-permissions).

### Optional: use an existing Ubuntu template

Set `template_vm_id` only if you prefer an existing template instead of the
download/import flow. Terraform will then create only the VM clone.

The template is a prerequisite rather than a Terraform-managed resource, so
Terraform cannot accidentally replace your base image. Follow Proxmox's
[Cloud-Init guide](https://pve.proxmox.com/wiki/Cloud-Init_Support).

1. Download an official Ubuntu **24.04 amd64 cloud image** from
   [Canonical](https://cloud-images.ubuntu.com/releases/noble/), selecting a
   dated release rather than `current`. Verify its signed SHA256SUMS using
   Canonical's instructions. Record the image filename, date and SHA256 beside
   your local configuration. Keep the resulting template immutable.
2. On Proxmox create an unused VM (for example 9000), with no installation ISO,
   SeaBIOS, a VirtIO SCSI controller, and one VirtIO NIC on the selected bridge.
   Delete the empty disk created by the wizard from this new VM only.
3. Copy the verified image to the Proxmox node. In its console, import it with
   `qm disk import 9000 /absolute/path/to/verified-ubuntu-image.img YOUR_STORAGE`.
   In the new VM's Hardware panel, attach the resulting Unused Disk as **scsi0**.
   Leave that disk at or below the desired guest disk size (40 GiB by default).
4. Add a CloudInit Drive on the selected storage. Set the boot order to scsi0.
   Use a serial console if needed by the cloud image. Leave the QEMU guest
   agent option disabled, matching this Terraform root.
5. Do not boot/personalize the template. Convert it to a template using the VM's
   context menu. Note its VM ID. The stock cloud image must retain cloud-init,
   the `ubuntu` account with passwordless sudo, key-only SSH, Python 3, and no
   swap. Custom images must be cleaned of machine identity and cloud-init state
   before templating. This root expects only scsi0 plus the cloud-init disk and
   one NIC; use a dedicated minimal template without extra disks or devices.

## Authenticate and plan

For an empty homelab where you want Codex to inspect the configuration first,
start with the [read-only API access steps](../../docs/proxmox-access.md).
The inspection token cannot provision anything. Expand its permissions using
the scoped provisioning commands in that guide when ready to provision.

Create a dedicated Proxmox API user and token in Datacenter > Permissions.
Use a scoped role allowing allocation and configuration/power/read of the
destination VM, allocation/read on storage, and access to the selected bridge.
The download flow also needs image allocation and node download permissions;
the clone flow needs source template clone/read instead.
Privilege-separated tokens need matching
ACLs on both the user and token. Consult the provider's authentication guide
above and your installed PVE API privilege documentation; do not use the
provider guide's broad example role verbatim. Both flows require only
API access, with no SSH credentials for the hypervisor.

Terraform verifies HTTPS. Trust the Proxmox CA on the operator workstation
after verifying its fingerprint through the host console, or use a certificate
issued by a CA your workstation already trusts. Do not disable TLS verification.

From the repository root:

```sh
cp terraform/proxmox/example.tfvars terraform/proxmox/local.tfvars
# Edit local.tfvars with your actual settings and PUBLIC SSH key.
# Set PROXMOX_VE_ENDPOINT to your verified HTTPS endpoint (ending in /).
# Load PROXMOX_VE_API_TOKEN from your password manager into the environment.
# Token format: user@pve!token-name=secret; never paste it into chat or tfvars.
terraform -chdir=terraform/proxmox init
terraform -chdir=terraform/proxmox plan -var-file=local.tfvars -out=host.tfplan
# Review: one new VM and, in default mode, one pinned image download.
terraform -chdir=terraform/proxmox apply host.tfplan
# Static addressing only; with DHCP, use the inventory instructions below:
terraform -chdir=terraform/proxmox output -raw ansible_inventory > ansible/inventory.yml
```

Local tfvars, plans, state and the generated real-host inventory are ignored.
Protect local state and its backups. Terraform receives only the public SSH
key; application secrets and backup passwords remain outside Terraform.
The VM has `prevent_destroy`; replacement needs a deliberate code change and
a reviewed recovery plan. Resize disks upward only. Cloud-init settings are
first-boot settings; changing them later may not reconfigure the running guest.

## Bootstrap and deploy

1. Open the new VM console and wait for cloud-init to finish. In DHCP mode,
   read the LAN address from its boot network table. Cloud-init also prints
   SSH host-key fingerprints; verify the fingerprint before accepting it on
   your workstation. The stock image uses key-only login, so console password
   login is not available. Read the boot output before attempting SSH.
2. Confirm `ssh ubuntu@VM_LAN_IP` works with your key, then run
   `cloud-init status --wait`, `swapon --show` (must be empty), and
   `sudo -n true`. With DHCP, copy `ansible/inventory.example.yml` to ignored
   `ansible/inventory.yml`, set `ansible_host` to this assigned LAN address,
   and set `ansible_user` to `ubuntu`. Pass `--private-key` to Ansible if the
   matching key is not loaded in your SSH agent.
3. Copy `ansible/vars.example.yml` to ignored `ansible/local-vars.yml`. Set
   the same public key and an `admin_cidrs` entry for your workstation's
   **LAN source address** as `/32` (or the VPN source address actually seen by
   the guest). A public-IP administrator CIDR will not match LAN SSH traffic.
4. Run `uv sync --locked`, then
   `uv run ansible-playbook ansible/bootstrap.yml -e @ansible/local-vars.yml`.
   This installs K3s inside the VM. Use a fresh dedicated VM only.
5. Follow README steps 2–4 to fetch kubeconfig, open the SSH tunnel, install
   shared HTTPS with `terraform/`, and deploy the website from its own repo.
   SSH targets the **VM's LAN IP**, never the Proxmox management IP.

## Internet access

DHCP is sufficient to get the VM and K3s running on the LAN. Its address may
change later; rediscover it and update the ignored inventory if SSH stops
reaching it. Before relying on router port forwarding, reserve the guest's
address in the router or configure a verified static address. Router changes
can wait until that stage.

For the existing HTTP-01 TLS flow, forward TCP **80 and 443** on your router
to the VM's reserved LAN IP. Set `terraform/`'s `server_ipv4` to your home's
**public IPv4**, and point the DNS records at that public address. Test from
mobile data: some routers do not support accessing the public IP from inside
the LAN. Keep port 80 open for certificate renewal.

If the router's WAN address differs from the public address, investigate double
NAT or ISP CGNAT. CGNAT or blocked inbound ports require an ISP public-IP option
or a tunnel design; the repository's current HTTP-01 setup needs adjustment
for a tunnel. Do not publish a private `10.x.x.x` address in public DNS.
Dynamic public IPs need DNS updates, which this repository does not automate.
For LAN-only use, test HTTP with a hosts-file entry and defer public ACME issuance.

With your Cloudflare DNS account, the direct-forwarding path starts by creating
the planned A records in DNS-only mode. First verify reachability and staging
certificate issuance. Cloudflare Tunnel is a separate option that can avoid
inbound forwarding and work through CGNAT, but it requires a tunnel connector
and an explicit TLS design; neither is deployed by this root. Choose that path
after checking your router WAN connection. Never forward Proxmox management.

Back up application data separately and enable the existing encrypted offsite
cluster backups before relying on the service. Proxmox snapshots on the same
physical disk do not cover loss of the homelab. VM startup on host boot is
enabled, but this remains a single physical machine with home power/internet
availability.

## Local verification (no host access)

```sh
terraform -chdir=terraform/proxmox init -backend=false
terraform -chdir=terraform/proxmox fmt -check
terraform -chdir=terraform/proxmox validate
terraform -chdir=terraform/proxmox test
```

Tests mock the provider and never contact Proxmox. They cover image selection,
checksum pinning, cloning/storage,
the Ansible inventory handoff and invalid network/capacity settings. A real
apply, image import, cloud-init and guest bootstrap still need provisioning
permissions and have not been exercised against the host.
