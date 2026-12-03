mock_provider "helm" {}

variables {
  kubeconfig_path = "/tmp/test-kubeconfig"
  domain          = "example.com"
  tunnel_id       = "00000000-0000-4000-8000-000000000001"
}

run "shared_connector_and_dns_plan" {
  command = plan
  assert {
    condition = (
      output.dns_records[0].name == "example.com" &&
      output.dns_records[1].name == "*.example.com" &&
      alltrue([for r in output.dns_records : r.type == "CNAME" && r.proxied && r.content == "00000000-0000-4000-8000-000000000001.cfargotunnel.com"])
    )
    error_message = "Apex and wildcard must use the same proxied tunnel destination."
  }
  assert {
    condition = (
      yamldecode(helm_release.tunnel.values[0]).existingSecret == "cloudflared-token" &&
      output.origin_url == "http://traefik.kube-system.svc.cluster.local:80"
    )
    error_message = "Terraform must reference an existing token Secret and route through shared Traefik."
  }
}

run "tokens_are_not_tunnel_ids" {
  command = plan
  variables { tunnel_id = "eyJnot-a-uuid" }
  expect_failures = [var.tunnel_id]
}

run "refuse_trusting_every_source" {
  command = plan
  variables { trusted_proxy_cidrs = ["0.0.0.0/0"] }
  expect_failures = [var.trusted_proxy_cidrs]
}
