variable "kubeconfig_path" {
  type        = string
  description = "Private kubeconfig using the local SSH API tunnel."
}

variable "hostname" {
  type        = string
  description = "Grafana's public hostname, already covered by wildcard DNS."
  validation {
    condition     = can(regex("^([a-z0-9]([a-z0-9-]*[a-z0-9])?\\.)+[a-z]{2,63}$", var.hostname))
    error_message = "Provide a lowercase hostname without scheme or path."
  }
}

variable "owner_email" {
  type        = string
  description = "Only this verified Google identity receives a Grafana role."
  validation {
    condition     = can(regex("^[a-z0-9._%+-]+@[a-z0-9.-]+\\.[a-z]{2,}$", var.owner_email))
    error_message = "Configure the owner's exact lowercase Google email."
  }
}

variable "public_ingress" {
  type        = bool
  default     = false
  description = "Publish Grafana after inspecting the private deployment and owner-only auth configuration."
}

variable "ingress_tls_enabled" {
  type        = bool
  default     = true
  description = "Disable for Cloudflare Tunnel, which terminates public HTTPS upstream."
}

variable "grafana_security_secret" {
  type        = string
  default     = "grafana-runtime"
  description = "Existing Kubernetes Secret with Grafana's secret_key, never a Terraform secret value."
}
