# -*- coding: utf-8 -*-
"""从 fat IPA 里取单架构 + 剥签名，产出“薄包”（签名兼容面最小）

用法：python thin_ipa.py in.ipa out.ipa [arm64|arm64e]
"""
import os, plistlib, struct, sys, zipfile

LC_CODE_SIGNATURE = 0x1D
CPU_ARM64 = 0x0100000C


def fat_slices(b):
    m = struct.unpack(">I", b[:4])[0]
    assert m in (0xCAFEBABE, 0xCAFEBABF), "不是 fat"
    n = struct.unpack(">I", b[4:8])[0]
    off = 8
    out = []
    for _ in range(n):
        if m == 0xCAFEBABE:
            ct, cs, o, sz, al = struct.unpack(">iIIII", b[off:off + 20])
            off += 20
        else:
            ct, cs, o, sz, al, _r = struct.unpack(">iIIIII", b[off:off + 24])
            off += 24
        out.append(dict(cputype=ct & 0xFFFFFFFF, subtype=cs & 0xFF, off=o, size=sz))
    return out


def strip_lc(buf):
    assert struct.unpack("<I", buf[:4])[0] == 0xFEEDFACF, "不是 64 位 Mach-O"
    ncmds, sizeofcmds = struct.unpack("<II", buf[16:24])
    p = 32
    for _ in range(ncmds):
        cmd, sz = struct.unpack("<II", buf[p:p + 8])
        if cmd == LC_CODE_SIGNATURE:
            dataoff, datasize = struct.unpack("<II", buf[p + 8:p + 16])
            end = 32 + sizeofcmds
            buf[p:end - sz] = buf[p + sz:end]
            buf[end - sz:end] = b"\x00" * sz
            struct.pack_into("<II", buf, 16, ncmds - 1, sizeofcmds - sz)
            if dataoff and dataoff + 4 <= len(buf):
                buf[dataoff:dataoff + 4] = b"\x00\x00\x00\x00"
            return True
        p += sz
    return False


def main():
    src, dst = sys.argv[1], sys.argv[2]
    want = (sys.argv[3] if len(sys.argv) > 3 else "arm64").lower()
    zin = zipfile.ZipFile(src)
    names = zin.namelist()
    app = [n.split("/")[1] for n in names if n.startswith("Payload/") and n.count("/") > 1][0]
    info = plistlib.loads(zin.read("Payload/%s/Info.plist" % app))
    exe_path = "Payload/%s/%s" % (app, info["CFBundleExecutable"])
    exe = zin.read(exe_path)

    if struct.unpack(">I", exe[:4])[0] not in (0xCAFEBABE, 0xCAFEBABF):
        print("[info] 已经是单架构，直接剥签名")
        buf = bytearray(exe)
        strip_lc(buf)
        thin = bytes(buf)
    else:
        sl = fat_slices(exe)
        want_sub = 2 if want == "arm64e" else 0
        pick = None
        for s in sl:
            print("  slice cputype=0x%08x subtype=%d size=%d" % (s["cputype"], s["subtype"], s["size"]))
            if s["cputype"] == CPU_ARM64 and s["subtype"] == want_sub:
                pick = s
        if pick is None:
            raise SystemExit("没找到 %s slice" % want)
        buf = bytearray(exe[pick["off"]:pick["off"] + pick["size"]])
        strip_lc(buf)
        thin = bytes(buf)
        print("  选中 subtype=%d，输出 %d 字节" % (pick["subtype"], len(thin)))

    with zipfile.ZipFile(dst, "w", zipfile.ZIP_DEFLATED) as zo:
        for n in names:
            zo.writestr(n, thin if n == exe_path else zin.read(n))
    print("[ok]", dst, os.path.getsize(dst), "B")


if __name__ == "__main__":
    main()