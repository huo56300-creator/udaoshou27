# -*- coding: utf-8 -*-
"""把 ow-bridge 的 endpoint/token 写进合并工程的 Info.plist（免手改）"""
import os, plistlib, sys

PKG = r"D:\project\uProject-App\27\wql-app-brand-beijixing-uduoduo"
BR = r"D:\project\bc_wugan_16.0 - 26.1\ow-bridge\.env"

def main():
    env = {}
    if os.path.exists(BR):
        for l in open(BR, encoding="utf-8"):
            if "=" in l and not l.strip().startswith("#"):
                k, v = l.strip().split("=", 1); env[k] = v
    host = env.get("OW_HOST", "127.0.0.1")
    port = env.get("OW_PORT", "8303")
    token = env.get("OW_INGEST_TOKEN", "")
    endpoint = sys.argv[1] if len(sys.argv) > 1 else "http://%s:%s/api/ow/upload" % (host, port)

    p = os.path.join(PKG, "Resources", "Info.plist")
    d = plistlib.load(open(p, "rb"))
    d["OWUploadEndpoint"] = endpoint
    if token:
        d["OWIngestToken"] = token
    plistlib.dump(d, open(p, "wb"), sort_keys=False)
    print("[ok] OWUploadEndpoint =", endpoint)
    print("[ok] OWIngestToken   =", (token[:8] + "...") if token else "(空)")

if __name__ == "__main__":
    main()