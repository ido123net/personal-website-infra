locals {
  # Reviewed against Canonical's HTTPS-published SHA256SUMS for this dated build.
  ubuntu_image_url    = "https://cloud-images.ubuntu.com/releases/noble/release-20261017/ubuntu-24.04-server-cloudimg-amd64.img"
  ubuntu_image_sha256 = "04e8f2461a16a44e78a370284471f29616cdd9baf1893df25807b71f985b6c94"
}

resource "proxmox_download_file" "ubuntu" {
  count               = var.template_vm_id == null ? 1 : 0
  node_name           = var.node_name
  datastore_id        = var.image_datastore_id
  content_type        = "import"
  file_name           = "ubuntu-24.04-20261017-amd64.qcow2"
  url                 = local.ubuntu_image_url
  checksum            = local.ubuntu_image_sha256
  checksum_algorithm  = "sha256"
  overwrite           = false
  overwrite_unmanaged = false
  verify              = true
}

resource "proxmox_virtual_environment_vm" "platform" {
  name          = var.name
  description   = "Dedicated Ubuntu K3s host managed by personal-website-infra"
  node_name     = var.node_name
  vm_id         = var.vm_id
  tags          = ["terraform", "personal-platform"]
  on_boot       = true
  started       = true
  boot_order    = ["scsi0"]
  scsi_hardware = "virtio-scsi-single"

  dynamic "clone" {
    for_each = var.template_vm_id == null ? [] : [var.template_vm_id]
    content {
      vm_id        = clone.value
      datastore_id = var.datastore_id
      full         = true
    }
  }

  operating_system {
    type = "l26"
  }

  serial_device {}
  vga {
    type = "serial0"
  }

  # Stock cloud images may lack the agent. Discover DHCP addresses from the
  # guest's cloud-init boot console or the router's connected-device list.
  agent {
    enabled = false
  }

  cpu {
    cores = var.cpu_cores
    type  = "host"
  }

  memory {
    dedicated = var.memory_mib
    floating  = 0
  }

  disk {
    datastore_id = var.datastore_id
    interface    = "scsi0"
    size         = var.disk_size_gib
    import_from  = var.template_vm_id == null ? proxmox_download_file.ubuntu[0].id : null
  }

  network_device {
    bridge = var.bridge
    model  = "virtio"
  }

  initialization {
    datastore_id = var.datastore_id
    dns {
      servers = var.dns_servers
    }
    ip_config {
      ipv4 {
        address = var.ipv4_address
        gateway = var.ipv4_address == "dhcp" ? null : var.ipv4_gateway
      }
    }
    user_account {
      username = "ubuntu"
      keys     = [trimspace(var.ssh_public_key)]
    }
  }

  lifecycle {
    prevent_destroy = true
    precondition {
      condition     = var.vm_id != var.template_vm_id
      error_message = "The platform VM must use a different ID from its template."
    }
    precondition {
      condition = var.ipv4_address == "dhcp" ? true : try(
        cidrhost("${var.ipv4_gateway}/${split("/", var.ipv4_address)[1]}", 0) == cidrhost(var.ipv4_address, 0) &&
        var.ipv4_gateway != split("/", var.ipv4_address)[0] &&
        var.ipv4_gateway != cidrhost(var.ipv4_address, 0) &&
        var.ipv4_gateway != cidrhost(var.ipv4_address, -1), false
      )
      error_message = "Static addressing requires a gateway at a different usable address in the VM's subnet."
    }
  }
}
