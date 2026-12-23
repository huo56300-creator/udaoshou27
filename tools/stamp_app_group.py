# -*- coding: utf-8 -*-
"""给 IPA 打上 App Group（Windows 可用）：改 Info.plist 的 WQLAppGroup + 生成配套 ent.plist

为什么需要：
  - 扫描器要求「App Group 容器」才拿得到沙箱扩展；group 要么写在 Info.plist（WQLAppGroup），
    要么由签名里的 com.apple.security.application-groups 在运行时自动发现。
  - 本工具负责把 group 写进 Info.plist，并把同一 group 写进 ent.plist（供 codesign/签名工具使用）。

用法：
  # 1) 从 profile 里自动取 group（推荐；profile 必须有 application-groups）
  python stamp_app_group.py --ipa OPENsrc-27-mha.ipa --profile xx.mobileprovision --out OPENsrc-27-mha-group.ipa

  # 2) 手填 group
  python stamp_app_group.py --ipa OPENsrc-27-mha.ipa --group group.com.xxx.yyy --team ABCDE12345 --out OPENsrc-27-mha-group.ipa

产物：
  <out>.ipa            改好 Info.plist 的包（仍未签名）
  <out>.ent.plist      与之一致的 entitlements（用它做 codesign --entitlements）
  <out>.sign.txt       直接可抄的签名命令
"""
import argparse, os, plistlib, shutil, struct, sys, zipfile

def profile_plist(path):
    raw = open(path, "rb").read()
    i = raw.find(b"<?xml")
    j = raw.find(b"</plist>")
    if i < 0 or j < 0:
        sys.exit("profile 里找不到 plist：%s" % path)
    return plistlib.loads(raw[i:j + len(b"</plist>")])

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ipa", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--group", default="")
    ap.add_argument("--profile", default="")
    ap.add_argument("--team", default="")
    ap.add_argument("--bundle", default="")
    a = ap.parse_args()

    group, team, appid_from_profile, pl = a.group, a.team, "", None
    if a.profile:
        pl = profile_plist(a.profile)
        ent = pl.get("Entitlements", {}) or {}
        gs = ent.get("com.apple.security.application-groups") or []
        if isinstance(gs, str):
            gs = [gs]
        if not group:
            if not gs:
                sys.exit("这个 profile 里没有 com.apple.security.application-groups —— 换 profile，或改用手填 --group")
            group = gs[0]
        team = team or ent.get("com.apple.developer.team-identifier") or ""
        appid_from_profile = ent.get("application-identifier") or ""
        print("[profile] %s | appid=%s | groups=%s" % (pl.get("Name"), appid_from_profile, gs))

    if not group:
        sys.exit("必须给 --group 或带 group 的 --profile")

    zin = zipfile.ZipFile(a.ipa)
    names = zin.namelist()
    app = [n.split("/")[1] for n in names if n.startswith("Payload/") and n.count("/") > 1][0]
    base = "Payload/%s/" % app
    info = plistlib.loads(zin.read(base + "Info.plist"))
    bundle = a.bundle or info.get("CFBundleIdentifier", "")
    if not team:
        sys.exit("缺 team id：用 --team，或给带 team 的 --profile")
    appid = "%s.%s" % (team, bundle)

    # 1) 改 Info.plist
    info["WQLAppGroup"] = group
    info_bytes = plistlib.dumps(info, fmt=plistlib.FMT_BINARY)

    # 2) 写 ent.plist（只放 profile 允许的键；group 必带）
    ents = {
        "application-identifier": appid,
        "com.apple.developer.team-identifier": team,
        "com.apple.security.application-groups": [group],
        "get-task-allow": bool((pl or {}).get("Entitlements", {}).get("get-task-allow", False)),
    }
    if pl:
        pent = pl.get("Entitlements", {}) or {}
        for k in ("keychain-access-groups", "com.apple.developer.associated-domains",
                  "aps-environment", "com.apple.developer.default-data-protection",
                  "com.apple.developer.icloud-container-identifiers"):
            if k in pent:
                ents[k] = pent[k]
        if appid_from_profile and not appid_from_profile.endswith("*") and appid_from_profile != appid:
            print("[warn] profile 的 App ID 是 %s，与 %s 不一致 → 装不上" % (appid_from_profile, appid))
        if appid_from_profile.endswith("*"):
            prefix = appid_from_profile[:-1]
            print("[info] profile 是通配 App ID %s → 本次用 %s" % (appid_from_profile, prefix + bundle))
    else:
        ents["keychain-access-groups"] = [appid]

    outdir = os.path.dirname(os.path.abspath(a.out))
    entp = a.out + ".ent.plist"
    plistlib.dump(ents, open(entp, "wb"), sort_keys=False)

    # 3) 重打包（保留其它条目字节，仅替换 Info.plist）
    with zipfile.ZipFile(a.out, "w", zipfile.ZIP_DEFLATED) as zo:
        for n in names:
            if n == base + "Info.plist":
                continue
            zo.writestr(n, zin.read(n))
        zo.writestr(base + "Info.plist", info_bytes)
    zin.close()

    # 4) 生成签名脚本
    sign = a.out + ".sign.txt"
    open(sign, "w", encoding="utf-8", newline="\n").write("""# macOS/Linux 上执行（Windows 请用签名工具并加载 ent.plist）
set -e
IPA=%s
ENT=%s
PROFILE=%s
CERT="iPhone Distribution: <你的证书名>"

rm -rf work && unzip -q "$IPA" -d work && cd work
cp "$PROFILE" Payload/%s.app/embedded.mobileprovision
rm -rf Payload/%s.app/_CodeSignature
codesign --force --sign "$CERT" --entitlements "$ENT" --generate-entitlement-der Payload/%s.app
codesign --verify --deep --strict --verbose=2 Payload/%s.app
codesign -d --entitlements :- Payload/%s.app | head -40
otool -l Payload/%s.app/%s | grep -c LC_CODE_SIGNATURE
cd .. && zip -qry signed.ipa Payload
""" % (os.path.abspath(a.out), os.path.abspath(entp), os.path.abspath(a.profile) if a.profile else "<你的.mobileprovision>",
           app, app, app, app, app, app, info.get("CFBundleExecutable", app)))

    print("[ok] %s" % a.out)
    print("     bundle=%s  WQLAppGroup=%s" % (bundle, group))
    print("[ok] %s" % entp)
    print("[ok] %s" % sign)
    print("\n下一步：用 ent.plist 签名（或让签名工具加载它），然后自检：")
    print("  python tools/inspect_signature.py <signed.ipa> --profile <profile>")

if __name__ == "__main__":
    main()