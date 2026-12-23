# -*- coding: utf-8 -*-
"""生成“能被 profile 接受”的 entitlements（闪退头号原因是 entitlements ⊄ profile）

用法 A（从 profile 反推，最稳）：
  python make_entitlements.py --from-profile xxx.mobileprovision --bundle com.apple.mobile.MobileHouseArrest2 --out ent.plist
用法 B（手填团队号，默认只出最小集）：
  python make_entitlements.py --team ABCDE12345 --bundle com.apple.mobile.MobileHouseArrest2 --out ent.plist
可选加项（只有 profile 里有才加）：
  --keychain GROUP ...   额外 keychain-access-groups
  --with-token           加 com.apple.token（**普通 profile 没有，别加**）
  --associated-domains * 加关联域（profile 有才加）
  --aps production|development
  --get-task-allow       开发调试（必须与 profile 一致）
"""
import argparse, plistlib, re, sys

def load_profile(path):
    raw = open(path, "rb").read()
    i = raw.find(b"<?xml")
    j = raw.find(b"</plist>")
    if i < 0 or j < 0:
        sys.exit("profile 里找不到 plist（不是合法 mobileprovision？）")
    pl = plistlib.loads(raw[i:j + len(b"</plist>")])
    ent = pl.get("Entitlements", {}) or {}
    return pl, ent

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--from-profile", help=".mobileprovision 路径（推荐）")
    ap.add_argument("--team", help="Team ID（无 profile 时手填）")
    ap.add_argument("--bundle", required=True, help="必须等于 Info.plist 的 CFBundleIdentifier")
    ap.add_argument("--group", action="append", default=[],
                    help="App Group（可多次，如 group.com.xxx.yy）；--from-profile 未带时会补上")
    ap.add_argument("--keychain", action="append", default=[])
    ap.add_argument("--with-token", action="store_true")
    ap.add_argument("--associated-domains")
    ap.add_argument("--aps")
    ap.add_argument("--get-task-allow", action="store_true")
    ap.add_argument("--out", default="ent.plist")
    a = ap.parse_args()

    out = {}
    if a.from_profile:
        pl, ent = load_profile(a.from_profile)
        team = ent.get("com.apple.developer.team-identifier") or a.team
        appid = ent.get("application-identifier") or ""
        print("[profile] name=%r" % pl.get("Name"))
        print("[profile] appid=%r team=%r devices=%d expires=%s" % (
            appid, team, len(pl.get("ProvisionedDevices", []) or []), pl.get("ExpirationDate")))
        if appid.endswith("*"):
            # 通配 profile：把 * 换成实际 bundle
            prefix = appid[:-1]
            out["application-identifier"] = prefix + a.bundle
        else:
            if a.bundle not in appid:
                print("[warn] profile 的 App ID 是 %r，与 --bundle %r 不匹配 → 会闪退；"
                      "要么换 bundle，要么用匹配的 profile" % (appid, a.bundle))
            out["application-identifier"] = appid
        out["com.apple.developer.team-identifier"] = team
        out["get-task-allow"] = bool(ent.get("get-task-allow", False))
        # 只保留 profile 允许的 keychain 组
        kc = ent.get("keychain-access-groups")
        if kc:
            out["keychain-access-groups"] = list(kc)
        pg = ent.get("com.apple.security.application-groups") or []
        if isinstance(pg, str):
            pg = [pg]
        groups = list(a.group) or list(pg)
        if groups:
            out["com.apple.security.application-groups"] = groups
            if pg and not a.group:
                print("[profile] application-groups =", list(pg))
            elif a.group and pg and set(a.group) - set(pg):
                print("[warn] 你给的 group %s 不在 profile 的 %s 里 → 会被签名拒绝" % (a.group, list(pg)))
        for k in ("com.apple.developer.associated-domains", "aps-environment",
                  "com.apple.developer.default-data-protection"):
            if k in ent:
                out[k] = ent[k]
    else:
        if not a.team:
            sys.exit("--team 或 --from-profile 必须给一个")
        out["application-identifier"] = "%s.%s" % (a.team, a.bundle)
        out["com.apple.developer.team-identifier"] = a.team
        out["get-task-allow"] = bool(a.get_task_allow)
        kc = ["%s.%s" % (a.team, a.bundle)] + ["%s.%s" % (a.team, k) for k in a.keychain]
        if a.with_token:
            kc.append("%s.com.apple.token" % a.team)
        out["keychain-access-groups"] = kc
        if a.associated_domains:
            out["com.apple.developer.associated-domains"] = a.associated_domains
        if a.group:
            out["com.apple.security.application-groups"] = list(a.group)
        if a.aps:
            out["aps-environment"] = a.aps

    plistlib.dump(out, open(a.out, "wb"), sort_keys=False)
    print("\n[ok] %s" % a.out)
    for k, v in out.items():
        print("  %-42s = %r" % (k, v))
    print("\n签名：")
    print('  codesign --force --sign "iPhone Distribution: <证书>" --entitlements %s --generate-entitlement-der Payload/OPENsrc.app' % a.out)
    print("  codesign --verify --deep --strict --verbose=2 Payload/OPENsrc.app")

if __name__ == "__main__":
    main()