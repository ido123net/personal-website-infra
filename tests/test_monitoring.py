import shutil
import subprocess
import unittest
from pathlib import Path

import jmespath
import yaml

CHART = Path(__file__).resolve().parents[1] / "terraform/charts/monitoring"


@unittest.skipUnless(shutil.which("helm"), "Helm is required for rendered monitoring tests")
class MonitoringTests(unittest.TestCase):
    def render(self, *values):
        command = [
            "helm",
            "template",
            "monitoring",
            str(CHART),
            "--namespace",
            "higayon",
            "--set",
            "ownerEmail=owner@example.com",
            "--set",
            "grafanaSecuritySecret=grafana-runtime",
            "--set",
            "grafanaPersistence.enabled=true",
        ]
        for value in values:
            command.extend(["--set", value])
        return list(yaml.safe_load_all(subprocess.check_output(command, text=True)))

    def test_google_role_expression_denies_other_or_unverified_identities(self):
        resources = self.render()
        deployment = next(
            r for r in resources if r["kind"] == "Deployment" and r["metadata"]["name"] == "grafana"
        )
        container = deployment["spec"]["template"]["spec"]["containers"][0]
        env = {entry["name"]: entry for entry in container["env"]}
        expression = env["GF_AUTH_GOOGLE_ROLE_ATTRIBUTE_PATH"]["value"]
        for claims, expected in [
            ({"email": "owner@example.com", "email_verified": True}, "Admin"),
            ({"email": "other@example.com", "email_verified": True}, False),
            ({"email": "owner@example.com", "email_verified": False}, False),
            ({"email": "owner@example.com"}, False),
            ({}, False),
        ]:
            with self.subTest(claims=claims):
                self.assertEqual(jmespath.search(expression, claims), expected)
        for key in ["ROLE_ATTRIBUTE_STRICT", "VALIDATE_ID_TOKEN", "USE_PKCE"]:
            self.assertEqual(env[f"GF_AUTH_GOOGLE_{key}"]["value"], "true")
        for key in ["GF_AUTH_BASIC_ENABLED", "GF_AUTH_ANONYMOUS_ENABLED"]:
            self.assertEqual(env[key]["value"], "false")
        refs = [e["valueFrom"]["secretKeyRef"] for e in container["env"] if "valueFrom" in e]
        self.assertCountEqual(
            refs,
            [
                {"name": "higayon-runtime", "key": "GOOGLE_CLIENT_ID"},
                {"name": "higayon-runtime", "key": "GOOGLE_CLIENT_SECRET"},
                {"name": "grafana-runtime", "key": "secret_key"},
            ],
        )
        self.assertFalse(any(r["kind"] in {"Secret", "Ingress"} for r in resources))

    def test_tunnel_only_publishes_grafana_and_preserves_storage(self):
        resources = self.render("publicIngress=true", "ingressTLS=false")
        ingress = [r for r in resources if r["kind"] == "Ingress"]
        self.assertEqual(len(ingress), 1)
        self.assertEqual(ingress[0]["metadata"]["name"], "grafana")
        self.assertNotIn("tls", ingress[0]["spec"])
        self.assertEqual(
            ingress[0]["metadata"]["annotations"],
            {
                "traefik.ingress.kubernetes.io/router.entrypoints": "web",
            },
        )
        self.assertCountEqual(
            [r["metadata"]["name"] for r in resources if r["kind"] == "PersistentVolumeClaim"],
            ["grafana-data", "prometheus-data"],
        )
        for resource in resources:
            if resource["kind"] == "Deployment":
                image = resource["spec"]["template"]["spec"]["containers"][0]["image"]
                self.assertRegex(image, r"@sha256:[a-f0-9]{64}$")

    def test_existing_tls_mode_is_preserved(self):
        ingress = next(r for r in self.render("publicIngress=true") if r["kind"] == "Ingress")
        self.assertEqual(ingress["spec"]["tls"][0]["secretName"], "grafana-tls")
        self.assertEqual(
            ingress["metadata"]["annotations"],
            {
                "cert-manager.io/cluster-issuer": "letsencrypt-production",
            },
        )
