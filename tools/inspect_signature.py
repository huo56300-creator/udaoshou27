# -*- coding: utf-8 -*-
"""在 Windows 上检查一个 IPA 的「真实签名内容」——不用 macOS。

用途：确认你重签后的包到底带了哪些 entitlements（尤其 com.apple.security.application-groups），
      以及 Info.plist 里的 WQLAppGroup 是否与签名里的 group 一致。

用法：
  python inspect_signature.py OPENsrc-27-mha.ipa                # 只看签名/entitlements
  python inspect_signature.py OPENsrc-27-mha.ipa --profile x.mobileprovision   # 顺带比对 profile
输出：架构、签名段、CodeDirectory、entitlements(XML/DER)、Info.plist 关键键、profile 的 App ID 与 group。
"""
import argparse, io, os, plistlib, re, struct, sys, zipfile

CSMAGIC_EMBEDDED_SIGNATURE = 0xfade0cc0
CSMAGIC_CODEDIRECTORY = 0xfade0c02
CSMAGIC_EMBEDDED_ENTITLEMENTS = 0xfade7171
CSMAGIC_EMBEDDED_DER_ENTITLEMENTS = 0xfade7172
LC_CODE_SIGNATURE = 0x1d


def load_ipa(path):
    z = zipfile.ZipFile(path)
    names = z.namelist()
    app = [n.split("/")[1] for n in names if n.startswith("Payload/") and n.count("/") > 1][0]
    base = "Payload/%s/" % app
    info = plistlib.loads(z.read(base + "Info.plist"))
    exe = z.read(base + info.get("CFBundleExecutable", app))
    return z, names, base, info, exe


def slices(exe):
    m = struct.unpack(">I", exe[:4])[0]
    if m in (0xCAFEBABE, 0xCAFEBABF):
        n = struct.unpack(">I", exe[4:8])[0]
        off = 8
        out = []
        for _ in range(n):
            if m == 0xCAFEBABE:
                ct, cs, o, sz, al = struct.unpack(">iIIII", exe[off:off + 20])
                off += 20
            else:
                ct, cs, o, sz, al, _r = struct.unpack(">iIIIII", exe[off:off + 24])
                off += 24
            out.append((ct, exe[o:o + sz]))
        return out, "fat(%d)" % n
    return [(struct.unpack("<i", exe[4:8])[0], exe)], "thin"


def code_signature(b):
    """返回 (dataoff, datasize) 或 None"""
    magic = struct.unpack("<I", b[:4])[0]
    if magic != 0xFEEDFACF:
        return None
    ncmds = struct.unpack("<I", b[16:20])[0]
    off = 32
    for _ in range(ncmds):
        cmd, sz = struct.unpack("<II", b[off:off + 8])
        if cmd == LC_CODE_SIGNATURE:
            dataoff, datasize = struct.unpack("<II", b[off + 8:off + 16])
            return dataoff, datasize
        off += sz
    return None


def parse_superblob(b):
    magic, length, count = struct.unpack(">III", b[:12])
    if magic != CSMAGIC_EMBEDDED_SIGNATURE:
        return {}
    out = {}
    off = 12
    for _ in range(count):
        t, o = struct.unpack(">II", b[off:off + 8])
        off += 8
        m2, l2 = struct.unpack(">II", b[o:o + 8])
        out[t] = (m2, b[o:o + l2], o)
    return out


def der_strings(der):
    """从 DER entitlements 里粗略抽取可见字符串（key/值），够核对 group/appid 用"""
    out = []
    i = 0
    n = len(der)
    while i < n:
        tag = der[i]
        i += 1
        if i >= n:
            break
        ln = der[i]
        i += 1
        if ln & 0x80:
            k = ln & 0x7F
            if k == 0 or i + k > n:
                break
            ln = int.from_bytes(der[i:i + k], "big")
            i += k
        if i + ln > n:
            break
        if tag in (0x0C, 0x16, 0x13, 0x1A):  # UTF8String / IA5String / PrintableString / VisibleString
            try:
                out.append(der[i:i + ln].decode("utf-8", "replace"))
            except Exception:
                pass
        elif tag in (0x30, 0x31):  # SEQUENCE / SET：继续往里走
            out.extend(der_strings(der[i:i + ln]))
            i += ln
            continue
        i += ln
    return out


def profile_info(path):
    raw = open(path, "rb").read()
    i = raw.find(b"<?xml")
    j = raw.find(b"</plist>")
    if i < 0 or j < 0:
        return None
    return plistlib.loads(raw[i:j + len(b"</plist>")])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("ipa")
    ap.add_argument("--profile", help="同时比对 .mobileprovision")
    a = ap.parse_args()

    z, names, base, info, exe = load_ipa(a.ipa)
    print("== IPA ==")
    print("  file        :", os.path.basename(a.ipa), "(%d B)" % os.path.getsize(a.ipa))
    print("  app         :", base.rstrip("/"))
    print("  bundle id   :", info.get("CFBundleIdentifier"))
    print("  executable  :", info.get("CFBundleExecutable"), "(%d B)" % len(exe))
    print("  WQLAppGroup :", repr(info.get("WQLAppGroup")))
    print("  WQLStartURL :", info.get("WQLStartURL"))
    print("  OWEndpoint  :", info.get("OWUploadEndpoint"))

    sl, kind = slices(exe)
    print("\n== 架构 ==")
    print("  ", kind, ["0x%08x" % ct for ct, _ in sl])

    print("\n== 签名 ==")
    print("  _CodeSignature/ :", len([n for n in names if "_CodeSignature" in n]), "个条目")
    print("  embedded.mobileprovision :", "有" if any(n.endswith("embedded.mobileprovision") for n in names) else "无")
    signed_any = False
    ents_xml = None
    for i, (ct, b) in enumerate(sl):
        cs = code_signature(b)
        if not cs:
            print("  slice%d: 无 LC_CODE_SIGNATURE（未签名）" % i)
            continue
        signed_any = True
        dataoff, datasize = cs
        blob = b[dataoff:dataoff + datasize]
        parsed = parse_superblob(blob)
        types = {0: "CodeDirectory", 2: "Requirements", 5: "Entitlements(XML)", 7: "Entitlements(DER)"}
        print("  slice%d: LC_CODE_SIGNATURE off=%d size=%d | blobs=%s"
              % (i, dataoff, datasize, ",".join(types.get(t, str(t)) for t in sorted(parsed))))
        if 0 in parsed:
            cd = parsed[0][1]
            if len(cd) >= 44:
                version = struct.unpack(">I", cd[8:12])[0]
                flags = struct.unpack(">I", cd[12:16])[0]
                ident_off = struct.unpack(">I", cd[20:24])[0]
                ident = cd[ident_off:].split(b"\x00")[0].decode("utf-8", "replace")
                print("      CodeDirectory ver=0x%x flags=0x%x identifier=%r" % (version, flags, ident))
                if flags & 0x2:
                    print("      ⚠ flags 含 adhoc(0x2)：非越狱/TrollStore 环境会被杀")
        if 5 in parsed:
            body = parsed[5][1][8:]
            try:
                d = plistlib.loads(body)
                ents_xml = d
                print("      Entitlements(XML):")
                for k in ("application-identifier", "com.apple.developer.team-identifier",
                          "com.apple.security.application-groups", "keychain-access-groups",
                          "get-task-allow", "aps-environment", "com.apple.developer.associated-domains"):
                    if k in d:
                        print("        %-44s = %r" % (k, d[k]))
            except Exception as e:
                print("      Entitlements(XML) 解析失败:", e)
        if 7 in parsed:
            ss = der_strings(parsed[7][1][8:])
            print("      Entitlements(DER) 可见字符串:", [s for s in ss if len(s) < 80][:14])

    if not signed_any:
        print("\n  ⇒ 结论：这个 IPA 完全没有签名段。TrollStore 可直接装；用证书装必须先做签名。")
    else:
        groups = None
        if ents_xml:
            groups = ents_xml.get("com.apple.security.application-groups")
        ipg = info.get("WQLAppGroup")
        print("\n== App Group 一致性 ==")
        print("  签名 entitlements group :", groups)
        print("  Info.plist WQLAppGroup  :", repr(ipg))
        if groups and ipg and (ipg in groups):
            print("  ✅ 一致")
        elif groups and not ipg:
            print("  ✅ 运行时会从签名自动发现（Info.plist 留空也能用）")
        elif not groups:
            print("  ❌ 签名里没有 application-groups → 扫描会中止（这是你当前的现象）")
        else:
            print("  ❌ Info.plist 指向的 group 不在签名里 → 会被拒")

    if a.profile:
        pl = profile_info(a.profile)
        print("\n== profile ==")
        if not pl:
            print("  解析失败（不是合法 mobileprovision？）")
        else:
            ent = pl.get("Entitlements", {}) or {}
            print("  Name                   :", pl.get("Name"))
            print("  App ID                 :", ent.get("application-identifier"))
            print("  team                   :", ent.get("com.apple.developer.team-identifier"))
            print("  application-groups     :", ent.get("com.apple.security.application-groups"))
            print("  get-task-allow         :", ent.get("get-task-allow"))
            print("  aps-environment        :", ent.get("aps-environment"))
            print("  devices                :", len(pl.get("ProvisionedDevices", []) or []))
            print("  expires                :", pl.get("ExpirationDate"))


if __name__ == "__main__":
    main()