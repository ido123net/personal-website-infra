mock_provider "proxmox" {}

variables {
  node_name      = "test-node"
  datastore_id   = "test-storage"
  bridge         = "vmbr1"
  template_vm_id = 9000
  ipv4_address   = "10.0.0.50/24"
  ipv4_gateway   = "10.0.0.1"
  ssh_public_key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFixtureOnlyNotAnActualPublicKey"
}

run "clone_and_bootstrap_handoff" {
  command = plan
  assert {
    condition = (
      proxmox_virtual_environment_vm.platform.clone[0].full &&
      proxmox_virtual_environment_vm.platform.clone[0].vm_id == 9000 &&
      proxmox_virtual_environment_vm.platform.network_device[0].bridge == "vmbr1" &&
      proxmox_virtual_environment_vm.platform.disk[0].datastore_id == "test-storage" &&
      proxmox_virtual_environment_vm.platform.initialization[0].datastore_id == "test-storage"
    )
    error_message = "Cloning must use the selected template, bridge and storage for both disks."
  }
  assert {
    condition = (
      yamldecode(output.ansible_inventory).all.children.platform.hosts.personal.ansible_host == "10.0.0.50" &&
      yamldecode(output.ansible_inventory).all.children.platform.hosts.personal.ansible_user ==
      proxmox_virtual_environment_vm.platform.initialization[0].user_account[0].username &&
      output.server_ipv4 == "10.0.0.50"
    )
    error_message = "Ansible must target the cloud-init account at the private host address without a prefix."
  }
}

run "outside_gateway_rejected" {
  command = plan
  variables { ipv4_gateway = "10.1.0.1" }
  expect_failures = [proxmox_virtual_environment_vm.platform]
}

run "empty_host_imports_pinned_image" {
  command = plan
  variables { template_vm_id = null }
  assert {
    condition = (
      length(proxmox_download_file.ubuntu) == 1 &&
      proxmox_download_file.ubuntu[0].datastore_id == "local" &&
      proxmox_download_file.ubuntu[0].content_type == "import" &&
      proxmox_download_file.ubuntu[0].checksum_algorithm == "sha256" &&
      proxmox_download_file.ubuntu[0].checksum == "04e8f2461a16a44e78a370284471f29616cdd9baf1893df25807b71f985b6c94" &&
      !proxmox_download_file.ubuntu[0].overwrite_unmanaged &&
      proxmox_download_file.ubuntu[0].verify &&
      length(proxmox_virtual_environment_vm.platform.clone) == 0
    )
    error_message = "An empty host must import the checksum-pinned image over verified HTTPS without requiring a template or overwriting unmanaged files."
  }
}

run "dhcp_needs_no_static_address_or_gateway" {
  command = plan
  variables {
    ipv4_address = "dhcp"
    ipv4_gateway = null
  }
  assert {
    condition = (
      proxmox_virtual_environment_vm.platform.initialization[0].ip_config[0].ipv4[0].address == "dhcp" &&
      proxmox_virtual_environment_vm.platform.initialization[0].ip_config[0].ipv4[0].gateway == null &&
      output.server_ipv4 == null && output.ansible_inventory == null
    )
    error_message = "DHCP must omit the static gateway and outputs rather than generate an inventory targeting the word dhcp."
  }
}

run "dhcp_omits_leftover_static_gateway" {
  command = plan
  variables { ipv4_address = "dhcp" }
  assert {
    condition     = proxmox_virtual_environment_vm.platform.initialization[0].ip_config[0].ipv4[0].gateway == null
    error_message = "A gateway left in local configuration must not override the DHCP-assigned route."
  }
}

run "static_address_needs_gateway" {
  command = plan
  variables { ipv4_gateway = null }
  expect_failures = [proxmox_virtual_environment_vm.platform]
}

run "gateway_cannot_be_guest" {
  command = plan
  variables { ipv4_gateway = "10.0.0.50" }
  expect_failures = [proxmox_virtual_environment_vm.platform]
}

run "template_cannot_be_target" {
  command = plan
  variables { vm_id = 9000 }
  expect_failures = [proxmox_virtual_environment_vm.platform]
}

run "network_address_rejected" {
  command = plan
  variables { ipv4_address = "10.0.0.0/24" }
  expect_failures = [var.ipv4_address]
}

run "broadcast_address_rejected" {
  command = plan
  variables { ipv4_address = "10.0.0.255/24" }
  expect_failures = [var.ipv4_address]
}

run "bootstrap_ram_minimum" {
  command = plan
  variables { memory_mib = 2048 }
  expect_failures = [var.memory_mib]
}
