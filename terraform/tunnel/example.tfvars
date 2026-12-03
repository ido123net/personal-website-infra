kubeconfig_path = "~/.kube/personal-website-infra.yaml"
domain          = "example.com"
tunnel_id       = "00000000-0000-4000-8000-000000000001"
# Only the existing Secret's name is passed to Terraform, never its token.
token_secret_name = "cloudflared-token"
