terraform {
  required_version = ">= 1.7, < 2.0"
  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "= 0.123.1"
    }
  }
}

# Endpoint and API token come from PROXMOX_VE_ENDPOINT and
# PROXMOX_VE_API_TOKEN, outside Terraform variables and state.
provider "proxmox" {
  insecure = false
}
