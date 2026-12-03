#!/usr/bin/env python3
"""Prepare a remotely managed tunnel without passing its token to Terraform.

This utility never changes DNS. Its default action only inspects the account.
"""

import argparse
import json
import os
import re
import stat
from pathlib import Path
from typing import Any
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import HTTPRedirectHandler, Request, build_opener

ORIGIN = "http://traefik.kube-system.svc.cluster.local:80"


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


class CloudflareAPI:
    def __init__(self, token: str):
        self.token = token
        self.opener = build_opener(NoRedirect())

    def request(self, method: str, path: str, payload: dict | None = None) -> Any:
        request = Request(
            "https://api.cloudflare.com/client/v4" + path,
            method=method,
            headers={
                "Authorization": "Bearer " + self.token,
                "Content-Type": "application/json",
            },
            data=json.dumps(payload).encode() if payload is not None else None,
        )
        try:
            with self.opener.open(request, timeout=30) as response:
                data = json.load(response)
        except HTTPError as error:
            # Do not echo response bodies or headers, which may contain secrets.
            raise RuntimeError(f"Cloudflare request failed: HTTP {error.code}") from None
        except (URLError, TimeoutError):
            raise RuntimeError(
                "Cloudflare connection failed; credentials were not displayed."
            ) from None
        if not data.get("success"):
            raise RuntimeError("Cloudflare rejected the request; check token permissions.")
        return data["result"]


def private_token(path: Path) -> str:
    if path.is_symlink() or not path.is_file():
        raise ValueError("API token must be stored in a regular private file.")
    if stat.S_IMODE(path.stat().st_mode) & 0o077:
        raise ValueError("Set the API token file permissions to 600 before using it.")
    token = path.read_text().strip()
    if len(token) < 20 or any(char.isspace() for char in token):
        raise ValueError("API token file is empty or malformed; contents were not displayed.")
    return token


def save_private(path: Path, contents: str) -> None:
    path.parent.mkdir(parents=True, mode=0o700, exist_ok=True)
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "w") as output:
        os.fchmod(output.fileno(), 0o600)
        output.write(contents)


def find_zone(api: CloudflareAPI, domain: str) -> dict:
    zones = api.request("GET", "/zones?" + urlencode({"name": domain}))
    zones = [zone for zone in zones if zone["name"] == domain]
    if len(zones) != 1:
        raise ValueError("Expected exactly one matching zone; check the token's zone scope.")
    return zones[0]


def list_tunnels(api: CloudflareAPI, account_id: str, name: str) -> list[dict]:
    query = urlencode({"is_deleted": "false", "name": name, "per_page": 100})
    tunnels = api.request("GET", f"/accounts/{account_id}/cfd_tunnel?{query}")
    return [tunnel for tunnel in tunnels if tunnel["name"] == name]


def normalized_config(config: dict) -> dict:
    result = dict(config)
    if result.get("originRequest") == {}:
        result.pop("originRequest")
    if result.get("warp-routing") == {"enabled": False}:
        result.pop("warp-routing")
    if "ingress" in result:
        result["ingress"] = [
            {key: value for key, value in route.items() if key != "originRequest" or value != {}}
            for route in result["ingress"]
        ]
    return result


def prepare_tunnel(api: CloudflareAPI, zone: dict, name: str) -> tuple[dict, str]:
    account = zone["account"]["id"]
    base = f"/accounts/{account}/cfd_tunnel"
    tunnels = list_tunnels(api, account, name)
    if len(tunnels) > 1:
        raise ValueError("Multiple tunnels have that name; refusing to choose one.")
    created = not tunnels
    if created:
        tunnel = api.request("POST", base, {"name": name, "config_src": "cloudflare"})
    else:
        tunnel = tunnels[0]
        if tunnel.get("config_src") != "cloudflare":
            raise ValueError("Existing tunnel is not remotely managed; no configuration changed.")
    tunnel_id = tunnel["id"]
    if not re.fullmatch(r"[0-9a-f-]{36}", tunnel_id):
        raise ValueError("Unexpected tunnel identifier; inspection required.")
    endpoint = f"{base}/{tunnel_id}"
    ingress = [
        {"hostname": zone["name"], "service": ORIGIN},
        {"hostname": "*." + zone["name"], "service": ORIGIN},
        {"service": "http_status:404"},
    ]
    config = {"ingress": ingress}
    if not created:
        current = normalized_config(
            api.request("GET", endpoint + "/configurations").get("config") or {}
        )
        # Preserve unrelated routes and other settings rather than replacing them.
        if current not in ({}, {"ingress": [{"service": "http_status:404"}]}, config):
            raise ValueError("Existing tunnel has other configuration; refusing to overwrite it.")
    api.request("PUT", endpoint + "/configurations", {"config": config})
    token = api.request("GET", endpoint + "/token")
    if not isinstance(token, str) or not token:
        raise ValueError("Cloudflare did not return a tunnel token.")
    metadata = {
        "id": tunnel_id,
        "name": name,
        "domain": zone["name"],
        "zone_id": zone["id"],
        "account_id": account,
        "origin": ORIGIN,
        "dns_records": [
            {
                "type": "CNAME",
                "name": hostname,
                "content": f"{tunnel_id}.cfargotunnel.com",
                "proxied": True,
                "ttl": 1,
            }
            for hostname in (zone["name"], "*." + zone["name"])
        ],
    }
    return metadata, token


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", nargs="?", default="inspect", choices=("inspect", "create"))
    parser.add_argument("--domain", required=True)
    parser.add_argument("--name", default="personal-homelab")
    parser.add_argument(
        "--api-token-file", type=Path, default=Path(".secrets/cloudflare-api-token")
    )
    parser.add_argument(
        "--tunnel-token-file", type=Path, default=Path(".secrets/cloudflare-tunnel-token")
    )
    parser.add_argument(
        "--metadata-file", type=Path, default=Path(".generated/cloudflare-tunnel.json")
    )
    args = parser.parse_args()
    if not re.fullmatch(r"([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,63}", args.domain):
        parser.error("Use a lowercase zone domain, without wildcard, scheme or path.")
    try:
        api = CloudflareAPI(private_token(args.api_token_file))
        zone = find_zone(api, args.domain)
        if args.action == "inspect":
            tunnels = list_tunnels(api, zone["account"]["id"], args.name)
            print(
                json.dumps(
                    {
                        "zone": zone["name"],
                        "tunnels": [
                            {key: tunnel.get(key) for key in ("id", "name", "status", "config_src")}
                            for tunnel in tunnels
                        ],
                    },
                    indent=2,
                )
            )
            return
        metadata, token = prepare_tunnel(api, zone, args.name)
        save_private(args.tunnel_token_file, token + "\n")
        save_private(args.metadata_file, json.dumps(metadata, indent=2) + "\n")
        print(f"Tunnel prepared: {metadata['id']}")
        print("Token saved privately. No DNS records were changed.")
    except (OSError, ValueError, RuntimeError) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
