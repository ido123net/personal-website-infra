# Copy to ignored local.tfvars. These are examples, not actual host details.
node_name    = "pve"
datastore_id = "local-lvm"
bridge       = "vmbr0"
# Optional: clone an existing template instead of importing the pinned image.
# template_vm_id = 9000
vm_id        = 201
ipv4_address = "dhcp"
# For static addressing instead, reserve the address before configuring:
# ipv4_address = "192.168.1.50/24"
# ipv4_gateway = "192.168.1.1"
ssh_public_key = "ssh-ed25519 REPLACE_WITH_YOUR_PUBLIC_KEY"
