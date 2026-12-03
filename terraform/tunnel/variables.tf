variable "kubeconfig_path" {
  type        = string
  description = "Private kubeconfig using the local SSH API tunnel."
}

variable "domain" {
  type = string
  validation {
    condition     = can(regex("^([a-z0-9]([a-z0-9-]*[a-z0-9])?\\.)+[a-z]{2,63}$", var.domain))
    error_message = "Provide a lowercase domain without scheme, wildcard or path."
  }
}

variable "tunnel_id" {
  type        = string
  description = "Public tunnel UUID, never the tunnel token."
  validation {
    condition     = can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.tunnel_id))
    error_message = "Provide the tunnel UUID, not a token or hostname."
  }
}

variable "token_secret_name" {
  type        = string
  description = "Existing Kubernetes Secret with a token key; create it outside Terraform."
  default     = "cloudflared-token"
  validation {
    condition     = can(regex("^[a-z0-9]([-a-z0-9]*[a-z0-9])?$", var.token_secret_name))
    error_message = "Use a Kubernetes Secret name."
  }
}

variable "trusted_proxy_cidrs" {
  type        = list(string)
  description = "Internal K3s pod networks that can contain the cloudflared connector."
  default     = ["10.42.0.0/16"]
  validation {
    condition = length(var.trusted_proxy_cidrs) > 0 && alltrue([
      for cidr in var.trusted_proxy_cidrs : can(cidrnetmask(cidr)) && try(tonumber(split("/", cidr)[1]) >= 16, false)
    ])
    error_message = "Use explicit internal IPv4 pod CIDRs of /16 or narrower; do not trust all sources."
  }
}
