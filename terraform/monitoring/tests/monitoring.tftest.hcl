mock_provider "helm" {}

variables {
  kubeconfig_path = "/tmp/test-kubeconfig"
  hostname        = "grafana.example.com"
  owner_email     = "owner@example.com"
}

run "private_monitoring_uses_existing_credentials" {
  command = plan
  assert {
    condition = (
      !yamldecode(helm_release.monitoring.values[0]).publicIngress &&
      yamldecode(helm_release.monitoring.values[0]).ownerEmail == "owner@example.com" &&
      yamldecode(helm_release.monitoring.values[0]).grafanaSecuritySecret == "grafana-runtime" &&
      yamldecode(helm_release.monitoring.values[0]).grafanaPersistence.enabled
    )
    error_message = "Monitoring starts privately and references an existing runtime Secret with persisted Grafana data."
  }
}

run "tunnel_origin_has_upstream_tls" {
  command = plan
  variables {
    public_ingress      = true
    ingress_tls_enabled = false
  }
  assert {
    condition     = yamldecode(helm_release.monitoring.values[0]).publicIngress && !yamldecode(helm_release.monitoring.values[0]).ingressTLS
    error_message = "The tunnel publishes Grafana through its internal HTTP entry point."
  }
}

run "unsafe_owner_expression_rejected" {
  command = plan
  variables { owner_email = "owner@example.com' || 'Admin" }
  expect_failures = [var.owner_email]
}
