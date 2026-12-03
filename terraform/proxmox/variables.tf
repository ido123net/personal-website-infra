variable "node_name" {
  type        = string
  description = "Existing Proxmox node containing the Ubuntu template."
}

variable "datastore_id" {
  type        = string
  description = "Existing storage for VM and cloud-init disks."
}

variable "bridge" {
  type        = string
  description = "Existing bridge connected to the home LAN."
  default     = "vmbr0"
}

variable "template_vm_id" {
  type        = number
  description = "Optional existing Ubuntu 24.04 cloud-init template; null imports the pinned official image directly."
  default     = null
  validation {
    condition     = var.template_vm_id == null ? true : var.template_vm_id >= 100 && floor(var.template_vm_id) == var.template_vm_id
    error_message = "Use an existing integer template VM ID of at least 100."
  }
}

variable "image_datastore_id" {
  type        = string
  description = "Existing directory storage with import content enabled, used for the pinned cloud image."
  default     = "local"
}

variable "vm_id" {
  type        = number
  description = "Unused VM ID for the dedicated K3s host."
  default     = 201
  validation {
    condition     = var.vm_id >= 100 && floor(var.vm_id) == var.vm_id
    error_message = "Use an unused integer VM ID of at least 100."
  }
}

variable "name" {
  type        = string
  default     = "personal-platform"
  description = "Hostname of the new Ubuntu VM."
}

variable "ipv4_address" {
  type        = string
  description = "Use dhcp for automatic addressing, or a reserved static LAN address with a prefix."
  default     = "dhcp"
  validation {
    condition = var.ipv4_address == "dhcp" || (can(cidrnetmask(var.ipv4_address)) && try(
      tonumber(split("/", var.ipv4_address)[1]) >= 1 &&
      tonumber(split("/", var.ipv4_address)[1]) <= 30 &&
      split("/", var.ipv4_address)[0] != cidrhost(var.ipv4_address, 0) &&
      split("/", var.ipv4_address)[0] != cidrhost(var.ipv4_address, -1), false
    ))
    error_message = "Use dhcp or a usable static IPv4 host address with a /1 through /30 prefix."
  }
}

variable "ipv4_gateway" {
  type        = string
  description = "Required for static addressing; ignored when ipv4_address is dhcp."
  default     = null
  validation {
    condition     = var.ipv4_gateway == null || can(cidrnetmask("${var.ipv4_gateway}/32"))
    error_message = "Use an IPv4 gateway address without a prefix."
  }
}

variable "dns_servers" {
  type        = list(string)
  description = "DNS resolvers reachable by the VM."
  default     = ["1.1.1.1", "9.9.9.9"]
  validation {
    condition     = length(var.dns_servers) > 0 && alltrue([for ip in var.dns_servers : can(cidrnetmask("${ip}/32"))])
    error_message = "Supply at least one IPv4 DNS resolver."
  }
}

variable "ssh_public_key" {
  type        = string
  description = "Public SSH key for the template's passwordless-sudo ubuntu user; never a private key."
  validation {
    condition     = can(regex("^ssh-(ed25519|rsa) [A-Za-z0-9+/=]+( .*)?$", trimspace(var.ssh_public_key)))
    error_message = "Supply a single OpenSSH ed25519 or RSA public key."
  }
}

variable "cpu_cores" {
  type        = number
  default     = 2
  description = "Dedicated host requires at least two virtual CPUs."
  validation {
    condition     = var.cpu_cores >= 2 && floor(var.cpu_cores) == var.cpu_cores
    error_message = "Allocate at least two whole CPU cores."
  }
}

variable "memory_mib" {
  type        = number
  default     = 4096
  description = "Fixed guest RAM in MiB. Leave sufficient RAM for Proxmox and other guests."
  validation {
    condition     = var.memory_mib >= 4096 && floor(var.memory_mib) == var.memory_mib
    error_message = "Allocate at least 4096 MiB of RAM."
  }
}

variable "disk_size_gib" {
  type        = number
  default     = 40
  description = "Root disk size; must also be at least the source template's disk size."
  validation {
    condition     = var.disk_size_gib >= 30 && floor(var.disk_size_gib) == var.disk_size_gib
    error_message = "Allocate at least 30 whole GiB."
  }
}
