output "server_ipv4" {
  description = "Static private LAN IP for SSH/Ansible; omitted for DHCP until discovered outside Terraform."
  value       = var.ipv4_address == "dhcp" ? null : split("/", var.ipv4_address)[0]
}

output "ansible_inventory" {
  description = "Inventory for static addressing only; with DHCP, discover the address and create the local inventory manually."
  value = var.ipv4_address == "dhcp" ? null : yamlencode({
    all = { children = { platform = { hosts = { personal = {
      ansible_host = split("/", var.ipv4_address)[0]
      ansible_user = "ubuntu"
    } } } } }
  })
}

output "vm_id" {
  description = "VM to select in Proxmox for its console."
  value       = proxmox_virtual_environment_vm.platform.vm_id
}

output "vm_mac_address" {
  description = "Identify the guest in the router's connected-device list, or reserve its address later."
  value       = proxmox_virtual_environment_vm.platform.network_device[0].mac_address
}
