import json
import shutil
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock

import yaml

from scripts.cloudflare_tunnel import (
    ORIGIN,
    CloudflareAPI,
    prepare_tunnel,
    private_token,
    save_private,
)


class CloudflareTunnelTests(unittest.TestCase):
    def setUp(self):
        self.zone = {"id": "zone", "name": "example.com", "account": {"id": "account"}}
        self.tunnel = {"id": "00000000-0000-4000-8000-000000000001", "name": "test"}

    def test_create_preserves_hostname_routing_and_never_writes_dns(self):
        api = Mock(spec=CloudflareAPI)
        api.request.side_effect = [[], self.tunnel, {}, "fixture-token"]
        metadata, token = prepare_tunnel(api, self.zone, "test")
        self.assertEqual(token, "fixture-token")
        writes = [call.args for call in api.request.call_args_list if call.args[0] != "GET"]
        self.assertEqual([call[0] for call in writes], ["POST", "PUT"])
        self.assertTrue(all(call[1].startswith("/accounts/account/cfd_tunnel") for call in writes))
        ingress = writes[1][2]["config"]["ingress"]
        self.assertEqual(ingress[0], {"hostname": "example.com", "service": ORIGIN})
        self.assertEqual(ingress[1], {"hostname": "*.example.com", "service": ORIGIN})
        self.assertEqual(ingress[-1], {"service": "http_status:404"})
        self.assertNotIn("fixture-token", json.dumps(metadata))
        self.assertTrue(all(r["proxied"] for r in metadata["dns_records"]))

    def test_existing_unrelated_routes_are_not_overwritten(self):
        api = Mock(spec=CloudflareAPI)
        api.request.side_effect = [
            [{**self.tunnel, "config_src": "cloudflare"}],
            {"config": {"ingress": [{"hostname": "other.example.com", "service": "ssh://host"}]}},
        ]
        with self.assertRaisesRegex(ValueError, "refusing to overwrite"):
            prepare_tunnel(api, self.zone, "test")
        self.assertTrue(all(call.args[0] == "GET" for call in api.request.call_args_list))

    def test_retry_recognizes_cloudflare_empty_defaults_without_recreating(self):
        api = Mock(spec=CloudflareAPI)
        api.request.side_effect = [
            [{**self.tunnel, "config_src": "cloudflare"}],
            {
                "config": {
                    "originRequest": {},
                    "warp-routing": {"enabled": False},
                    "ingress": [
                        {"hostname": "example.com", "service": ORIGIN, "originRequest": {}},
                        {"hostname": "*.example.com", "service": ORIGIN, "originRequest": {}},
                        {"service": "http_status:404", "originRequest": {}},
                    ],
                }
            },
            {},
            "fixture-token",
        ]
        metadata, _ = prepare_tunnel(api, self.zone, "test")
        self.assertEqual(metadata["id"], self.tunnel["id"])
        self.assertFalse(any(call.args[0] == "POST" for call in api.request.call_args_list))

    def test_duplicate_names_do_not_create_another_tunnel(self):
        api = Mock(spec=CloudflareAPI)
        api.request.return_value = [self.tunnel, self.tunnel]
        with self.assertRaisesRegex(ValueError, "Multiple tunnels"):
            prepare_tunnel(api, self.zone, "test")
        self.assertEqual(api.request.call_count, 1)

    def test_secret_files_are_private_and_symlinks_refused(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "token"
            value = "fixture-api-token-with-enough-characters"
            save_private(path, value)
            self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
            self.assertEqual(private_token(path), value)
            link = Path(directory) / "link"
            link.symlink_to(path)
            with self.assertRaises(OSError):
                save_private(link, "replacement")
            self.assertEqual(path.read_text(), value)
            path.chmod(0o644)
            with self.assertRaisesRegex(ValueError, "600"):
                private_token(path)


@unittest.skipUnless(shutil.which("helm"), "chart contract checks require Helm")
class TunnelChartTests(unittest.TestCase):
    def test_no_secret_or_public_service_and_preserved_https(self):
        chart = Path(__file__).resolve().parents[1] / "terraform/charts/tunnel"
        result = subprocess.run(
            ["helm", "template", "test", str(chart)],
            capture_output=True,
            text=True,
            check=True,
        )
        objects = {item["kind"]: item for item in yaml.safe_load_all(result.stdout)}
        self.assertEqual(set(objects), {"Deployment", "HelmChartConfig"})
        pod = objects["Deployment"]["spec"]["template"]["spec"]
        self.assertFalse(pod["automountServiceAccountToken"])
        self.assertEqual(pod["volumes"][0]["secret"]["secretName"], "cloudflared-token")
        container = pod["containers"][0]
        self.assertIn("--token-file", container["args"])
        self.assertNotIn("--token", container["args"])
        self.assertIn("@sha256:", container["image"])
        self.assertEqual(container["readinessProbe"]["httpGet"]["path"], "/ready")
        values = yaml.safe_load(objects["HelmChartConfig"]["spec"]["valuesContent"])
        self.assertEqual(values["service"]["spec"]["type"], "ClusterIP")
        headers = values["ports"]["web"]["forwardedHeaders"]
        self.assertFalse(headers["insecure"])
        self.assertEqual(headers["trustedIPs"], ["10.42.0.0/16"])
