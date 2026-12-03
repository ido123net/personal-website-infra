# Higayon owns the namespace, Google runtime Secret, metrics service and dashboards.
resource "helm_release" "monitoring" {
  name             = "personal-monitoring"
  namespace        = "higayon"
  create_namespace = false
  chart            = "${path.module}/../charts/monitoring"
  version          = yamldecode(file("${path.module}/../charts/monitoring/Chart.yaml")).version
  wait             = true
  atomic           = true
  timeout          = 480
  values = [yamlencode({
    hostname              = var.hostname
    ownerEmail            = var.owner_email
    publicIngress         = var.public_ingress
    ingressTLS            = var.ingress_tls_enabled
    grafanaSecuritySecret = var.grafana_security_secret
    grafanaPersistence    = { enabled = true, size = "1Gi" }
  })]
}
