output "dns_records" {
  description = "Review-only CNAME plan. Applying this root does not modify Cloudflare DNS."
  value = [for name in [var.domain, "*.${var.domain}"] : {
    name    = name
    type    = "CNAME"
    content = "${var.tunnel_id}.cfargotunnel.com"
    proxied = true
    ttl     = 1
  }]
}

output "origin_url" {
  description = "Internal origin for the tunnel's apex and wildcard hostname routes."
  value       = "http://traefik.kube-system.svc.cluster.local:80"
}
