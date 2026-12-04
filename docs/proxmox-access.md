# Proxmox API access for local inspection

The operator workstation can reach the Proxmox login page, but authenticated
API requests require a token. These steps create a dedicated read-only user,
allowing inspection before granting permissions for VM provisioning. They do
not create VMs, change host networking or grant a shell on the hypervisor.

## On the Proxmox host

Run in the Proxmox root shell, once:

```sh
pveum user add terraform@pve --comment "Personal platform automation"
pveum acl modify / --users terraform@pve --roles PVEAuditor
pveum user token add terraform@pve codex --privsep 0
```

If the user or token already exists, stop and inspect its permissions rather
than deleting or recreating it. The token creation command displays its secret
once. Copy it privately. Do not paste that command's output into chat.

The token inherits the user's read-only `PVEAuditor` permissions. This is why
`--privsep 0` is used here. It does not give the token administrator privileges.
The role can inspect the cluster, including future guests, but cannot create
or modify them. See the official
[role definitions](https://github.com/proxmox/pve-access-control/blob/master/src/PVE/AccessControl.pm)
and [token privilege model](https://github.com/proxmox/pve-access-control/blob/master/src/PVE/API2/User.pm).

Also obtain the public cluster CA certificate through this trusted console:

```sh
openssl x509 -in /etc/pve/pve-root-ca.pem -noout -fingerprint -sha256
cat /etc/pve/pve-root-ca.pem
```

This **certificate** is public and can be shared. Do not copy any CA private key
or files under `/etc/pve/priv/`.

## On the operator workstation

Inside this repository, save the full token in the ignored file
`.secrets/proxmox-api-token` as a single line:

```text
terraform@pve!codex=YOUR_TOKEN_SECRET
```

Use a local editor, without putting the value in shell history or chat. The
directory should have mode 0700 and the token file mode 0600. Save the public
CA certificate as `.secrets/proxmox-root-ca.pem` after comparing its SHA256
fingerprint to the one displayed by the Proxmox console. This establishes
trust without disabling HTTPS verification. Codex can then make authenticated
read-only requests using that CA and token without displaying the token.

The Terraform provider accepts `PROXMOX_VE_API_TOKEN` and
`PROXMOX_VE_ENDPOINT` through its environment. Tokens must stay out of tfvars,
state outputs and logs; application and backup secrets remain separate.

## Grant provisioning permissions

The read-only token intentionally cannot apply the VM plan. For the current
plan (VM 201, default image import), these commands grant write permissions
on that VM, the two datastores, the local bridge and the Proxmox node. Run them
in the Proxmox root shell only when ready to grant provisioning access:

```sh
pveum role add PersonalPlatform --privs "Datastore.AllocateSpace Datastore.AllocateTemplate Datastore.Audit SDN.Use Sys.AccessNetwork Sys.Audit Sys.Modify VM.Allocate VM.Audit VM.Config.CDROM VM.Config.Cloudinit VM.Config.CPU VM.Config.Disk VM.Config.HWType VM.Config.Memory VM.Config.Network VM.Config.Options VM.PowerMgmt"
pveum acl modify /vms/201 --users terraform@pve --roles PersonalPlatform
pveum acl modify /storage/local-lvm --users terraform@pve --roles PersonalPlatform
pveum acl modify /storage/local --users terraform@pve --roles PersonalPlatform
pveum acl modify /nodes/proxmox --users terraform@pve --roles PersonalPlatform
pveum acl modify /sdn/zones/localnetwork/vmbr0 --users terraform@pve --roles PersonalPlatform
```

The existing token inherits these grants, so there is no new token to copy.
These commands grant permission; they do not create the VM or download files.
If the role already exists, inspect it rather than replacing it blindly.

The image download API requires node-level `Sys.Modify` and `Sys.Audit`, plus
`Sys.AccessNetwork` on newer PVE versions and `Datastore.AllocateTemplate` on
the image store. `Sys.Modify` also permits changes to that node's settings; this
grant is broader than VM creation alone. This follows the pinned provider's
[image download requirements](https://github.com/bpg/terraform-provider-proxmox/blob/v0.123.1/docs/resources/download_file.md).
The Terraform configuration itself manages only its image and VM. Using a
pre-existing template avoids the image-download node grant, but needs clone
permissions on that template instead.

Follow the [VM guide](../terraform/proxmox/README.md) for deployment. The VM can
start with DHCP; router address reservation can wait until public access.

## Home-only trusted HTTPS

The current browser/API hostname uses a publicly trusted certificate on the
private LAN. See [home-only Proxmox HTTPS](proxmox-home-https.md) for the DNS
record, native certificate renewal and updated provider endpoint. The original
cluster CA remains useful for bootstrap, but an API client using the new
certificate should use the hostname and standard system CA trust.
