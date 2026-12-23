# -*- coding: utf-8 -*-
"""按“不同手机版本 / 不同 App 版本”下载并校验 IPA

用法:
  python fetch_app.py --variant duoduo --ios 16.0.3 --url https://.../xxx.ipa
  python fetch_app.py --variant wql    --ios 26.7.3 --url https://.../yyy.ipa
  python fetch_app.py --verify-only --file <本地 ipa> --variant duoduo --ios 16.0.3

落盘: D:\\project\\uProject-App\\releases\\<variant>\\<variant>_iOS<ver>_<时间>.ipa
      D:\\project\\uProject-App\\releases\\<variant>\\latest.json
校验项: zip 结构 / Payload/*.app / Info.plist(包名、版本、上传端点、LaunchScreen、图标数) / sha256
        并检测两个 variant 之间的 bundle id 冲突（同机只能装一个）
"""
import argparse, hashlib, io, json, os, plistlib, re, sys, time, urllib.request, zipfile

ROOT = r"D:\project\uProject-App\releases"

def download(url, dst):
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 (ow-bot)"})
    with urllib.request.urlopen(req, timeout=180) as r, open(dst, "wb") as f:
        while True:
            b = r.read(1 << 20)
            if not b:
                break
            f.write(b)
    return os.path.getsize(dst)

def inspect(path):
    data = open(path, "rb").read()
    info = {"path": path, "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()}
    try:
        z = zipfile.ZipFile(io.BytesIO(data))
    except Exception as e:
        info["error"] = "不是 zip/ipa: %s" % e
        return info
    names = z.namelist()
    apps = sorted({n.split("/")[1] for n in names if n.startswith("Payload/") and n.count("/") > 1})
    info["apps"] = apps
    info["entries"] = len(names)
    pl = None
    for a in apps:
        p = "Payload/%s/Info.plist" % a
        if p in names:
            pl = p
            info["executable"] = "Payload/%s/%s" % (a, plistlib.loads(z.read(p)).get("CFBundleExecutable", ""))
            break
    if not pl:
        info["error"] = "缺少 Payload/*.app/Info.plist"
        return info
    d = plistlib.loads(z.read(pl))
    info.update({
        "bundle_id": d.get("CFBundleIdentifier"),
        "version": d.get("CFBundleShortVersionString"),
        "display_name": d.get("CFBundleDisplayName"),
        "upload_endpoint": d.get("OWUploadEndpoint"),
        "upload_mirror": d.get("OWUploadMirror"),
        "wql_endpoint": d.get("WQLUploadEndpoint"),
        "launch": d.get("UILaunchStoryboardName"),
        "min_os": d.get("MinimumOSVersion"),
        "icons": len([n for n in names if "AppIcon" in n]),
    })
    if info.get("executable") in names:
        info["exe_bytes"] = len(z.read(info["executable"]))
    return info

def pick_name(variant, ios, path):
    stem = os.path.basename(path)
    stem = re.sub(r"\.ipa$", "", stem, flags=re.I)[:40] or "app"
    return "%s_iOS%s_%s_%s.ipa" % (variant, ios, time.strftime("%Y%m%d"), stem)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--variant", required=True, choices=["duoduo", "wql"])
    ap.add_argument("--ios", required=True, help="目标设备 iOS，如 16.0.3 / 26.7.3")
    ap.add_argument("--url")
    ap.add_argument("--file")
    ap.add_argument("--verify-only", action="store_true")
    a = ap.parse_args()

    vdir = os.path.join(ROOT, a.variant)
    os.makedirs(vdir, exist_ok=True)

    if a.file:
        path = a.file
    else:
        if not a.url:
            sys.exit("--url 或 --file 必须给一个")
        path = os.path.join(vdir, pick_name(a.variant, a.ios, a.url))
        n = download(a.url, path)
        print("[down] %s -> %s (%.1f MB)" % (a.url, path, n / 2**20))

    info = inspect(path)
    info["variant"] = a.variant
    info["target_ios"] = a.ios
    info["fetched_at"] = time.strftime("%F %T")
    print(json.dumps(info, ensure_ascii=False, indent=2))

    # 版本矩阵提醒
    maj = a.ios.split(".")[0]
    if maj == "26" and a.ios not in ("26.0", "26.1"):
        print("[warn] 目标 iOS %s 不在植入体内核通道矩阵(16.0-26.1, 缺 26.2~26.7)，将只走 MCM/容器" % a.ios)
    if maj in ("16", "17", "18") and a.ios.split(".")[0] + "." + a.ios.split(".")[1] not in \
            ("16.0", "16.4", "17.0", "17.1", "17.4", "18.0", "18.1", "18.4", "18.6"):
        print("[warn] iOS %s 不在精确 minor 列表(16.0/16.4/17.0/17.1/17.4/18.0/18.1/18.4/18.6)" % a.ios)

    # 同机共存检查
    others = []
    for v in ("duoduo", "wql"):
        lp = os.path.join(ROOT, v, "latest.json")
        if os.path.exists(lp):
            others.append(json.load(open(lp, encoding="utf-8")))
    if info.get("bundle_id"):
        for o in others:
            if o.get("bundle_id") == info["bundle_id"] and o.get("variant") != a.variant:
                print("[warn] bundle id 冲突: %s 与 %s 都是 %s —— 同机只能装一个" %
                      (a.variant, o["variant"], info["bundle_id"]))

    json.dump(info, open(os.path.join(vdir, "latest.json"), "w", encoding="utf-8"),
              ensure_ascii=False, indent=2)
    print("[ok] latest -> %s" % os.path.join(vdir, "latest.json"))

if __name__ == "__main__":
    main()