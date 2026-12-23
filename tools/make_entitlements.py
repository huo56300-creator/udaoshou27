# -*- coding: utf-8 -*-
"""按“你的团队号 + 目标 bundle id”生成可直接用于 codesign/ldid 的 entitlements
用法:
  python make_entitlements.py --team ABCDE12345 --bundle com.apple.mobile.MobileHouseArrest2 --out ent.plist
  python make_entitlements.py --team ABCDE12345 --bundle com.apple.mobile.MobileHouseArrest2 --keychain com.apple.token --out ent.plist
"""
import argparse, plistlib, sys

ap = argparse.ArgumentParser()
ap.add_argument("--team", required=True, help="10 位 Team ID，如 ABCDE12345")
ap.add_argument("--bundle", required=True, help="与 Info.plist 的 CFBundleIdentifier 完全一致")
ap.add_argument("--keychain", action="append", default=None,
                help="额外 keychain-access-groups（可多次），默认加 com.apple.token")
ap.add_argument("--associated-domains", default="*", help="关联域，默认 *；不需要就传空串")
ap.add_argument("--aps", default="", help="aps-environment（production/development），默认不加")
ap.add_argument("--get-task-allow", action="store_true", help="调试用（一般不要）")
ap.add_argument("--out", default="ent.plist")
a = ap.parse_args()

appid = "%s.%s" % (a.team, a.bundle)
kc = [appid]
for k in (a.keychain or ["com.apple.token"]):
    kc.append(k if k.startswith(a.team + ".") else "%s.%s" % (a.team, k.lstrip(".")))

d = {
    "application-identifier": appid,
    "com.apple.developer.team-identifier": a.team,
    "get-task-allow": bool(a.get_task_allow),
    "keychain-access-groups": kc,
}
if a.associated_domains:
    d["com.apple.developer.associated-domains"] = a.associated_domains
if a.aps:
    d["aps-environment"] = a.aps

plistlib.dump(d, open(a.out, "wb"), sort_keys=False)
print("[ok] %s" % a.out)
for k, v in d.items():
    print("  %-36s = %r" % (k, v))
print("\n签名（codesign，fat 双架构会一并签）：")
print('  codesign --force --sign "iPhone Distribution: <你的证书>" --entitlements %s --generate-entitlement-der Payload/OPENsrc.app' % a.out)
print("校验：")
print("  codesign --verify --deep --strict --verbose=2 Payload/OPENsrc.app")
print("  codesign -d --entitlements :- Payload/OPENsrc.app")