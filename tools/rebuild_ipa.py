# -*- coding: utf-8 -*-
"""把 IPA 重建成“最保守”的 zip：无 extra 字段、无目录条目、无 mac 垃圾、Info.plist 转二进制

有些 Windows 签名工具（i4Tools 等）解析 macOS `zip` 产物时会因为 extra 字段/目录条目/XML plist 报
“IPA 无法解析”。重建成标准结构即可。

用法：python rebuild_ipa.py in.ipa out.ipa
"""
import os, plistlib, sys, zipfile

DATE = (1980, 1, 1, 0, 0, 0)
SKIP_DIRS = ("__MACOSX/",)
ROOT_JUNK = (".DS_Store",)


def main():
    src, dst = sys.argv[1], sys.argv[2]
    zin = zipfile.ZipFile(src)
    names = zin.namelist()
    app = [n.split("/")[1] for n in names if n.startswith("Payload/") and n.count("/") > 1][0]
    info_path = "Payload/%s/Info.plist" % app
    info = plistlib.loads(zin.read(info_path))

    keep = []
    for n in names:
        if n.endswith("/"):
            continue                                  # 目录条目去掉
        if n.startswith(SKIP_DIRS) or "/._" in n:
            continue
        if n.rsplit("/", 1)[-1] in ROOT_JUNK:
            continue
        keep.append(n)

    with zipfile.ZipFile(dst, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as zo:
        for n in keep:
            data = zin.read(n)
            if n == info_path:
                data = plistlib.dumps(info, fmt=plistlib.FMT_BINARY, sort_keys=False)
            zi = zipfile.ZipInfo(n, date_time=DATE)
            zi.compress_type = zipfile.ZIP_DEFLATED
            zi.external_attr = (0o755 if n == "Payload/%s/%s" % (app, info["CFBundleExecutable"]) else 0o644) << 16
            zo.writestr(zi, data)

    print("[ok] %s  %d -> %d 字节，条目 %d -> %d"
          % (dst, os.path.getsize(src), os.path.getsize(dst), len(names), len(keep)))
    z2 = zipfile.ZipFile(dst)
    print("     testzip:", z2.testzip() or "ok",
          "| extra 字段:", any(i.extra for i in z2.infolist()),
          "| Info.plist 二进制:", z2.read(info_path)[:6] == b"bplist")

    # 二次确认可解析
    app2 = [n.split("/")[1] for n in z2.namelist() if n.startswith("Payload/") and n.count("/") > 1][0]
    d2 = plistlib.loads(z2.read("Payload/%s/Info.plist" % app2))
    print("     app=%s exe=%s bundle=%s" % (app2, d2.get("CFBundleExecutable"), d2.get("CFBundleIdentifier")))


if __name__ == "__main__":
    main()