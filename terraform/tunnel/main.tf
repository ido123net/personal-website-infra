resource "helm_release" "tunnel" {
  name             = "cloudflare-tunnel"
  namespace        = "cloudflare-tunnel"
  create_namespace = false # Namespace and runtime Secret are prepared out of band.
  chart            = "${path.module}/../charts/tunnel"
  version          = yamldecode(file("${path.module}/../charts/tunnel/Chart.yaml")).version
  atomic           = true
  wait             = true
  timeout          = 300
  values = [yamlencode({
    existingSecret    = var.token_secret_name
    trustedProxyCIDRs = var.trusted_proxy_cidrs
  })]
}
