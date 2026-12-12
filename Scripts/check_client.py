#!/usr/bin/env python3
"""Check an already built client's origin/environment against the intended server configuration."""
import argparse
import json
import plistlib
from pathlib import Path
from urllib.parse import urlsplit


def inspect(app, config):
    plist = app / "Info.plist"
    if not plist.exists():
        plist = app / "Contents/Info.plist"
    info = plistlib.loads(plist.read_bytes())
    stage = info.get("ShijingEnvironment")
    url = info.get("ShijingEndpoint", "").rstrip("/")
    if stage != config["APP_ENV"] or url != config["PUBLIC_BASE_URL"].rstrip("/"):
        raise ValueError("客户端的环境或服务地址与目标配置不一致")
    parsed = urlsplit(url)
    if not parsed.hostname or parsed.scheme not in {"http", "https"} or parsed.username or parsed.password or parsed.path or parsed.query or parsed.fragment:
        raise ValueError("客户端需要无凭据、无路径的有效服务地址")
    if stage == "production":
        if parsed.scheme != "https" or info["CFBundleIdentifier"].endswith(".acceptance"):
            raise ValueError("正式配置需要 HTTPS 及正式应用标识")
    return {"environment": stage, "origin": url, "bundleID": info["CFBundleIdentifier"],
            "version": info["CFBundleShortVersionString"], "build": info["CFBundleVersion"]}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", required=True, type=Path)
    parser.add_argument("--config", required=True, type=Path)
    args = parser.parse_args()
    try:
        values = inspect(args.app, json.loads(args.config.read_text()))
    except (OSError, KeyError, ValueError) as error:
        parser.exit(1, f"配置校验失败：{error}\n")
    print(json.dumps(values, ensure_ascii=False))
