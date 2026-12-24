# -*- coding: utf-8 -*-
"""剥离 IPA 里的伪签名（LC_CODE_SIGNATURE + blob），让签名工具必须从 profile 重新生成 entitlements

为什么要做：CI 里 Theos 的 ad-hoc 签名会带死 `4PT96G9XR2…` 的 entitlements，且不含
com.apple.security.application-groups。某些签名工具会“保留”这段 entitlements → 装上去要么被
amfid 杀，要么没有 App Group 导致扫描中止。剥掉后，工具只能按 profile 生成。

用法：python strip_sig.py in.ipa out.ipa
"""
import os, struct, sys, zipfile

LC_CODE_SIGNATURE = 0x1D


def slices(b):
    m = struct.unpack(">I", b[:4])[0]
    if m in (0xCAFEBABE, 0xCAFEBABF):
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
            out.append((o, sz))
        return out
    return [(0, len(b))]


def strip_slice(buf, base, size):
    """在 buf[base:base+size] 内移除 LC_CODE_SIGNATURE，返回被移除的 blob 范围"""
    assert struct.unpack("<I", buf[base:base + 4])[0] == 0xFEEDFACF, "不是 64 位 Mach-O"
    ncmds, sizeofcmds = struct.unpack("<II", buf[base + 16:base + 24])
    p = base + 32
    removed = 0
    blob = None
    for i in range(ncmds):
        cmd, sz = struct.unpack("<II", buf[p:p + 8])
        if cmd == LC_CODE_SIGNATURE:
            dataoff, datasize = struct.unpack("<II", buf[p + 8:p + 16])
            blob = (base + dataoff, datasize)
            # 把后面的 load command 往前挪
            rest = p + sz
            end = base + 32 + sizeofcmds
            buf[p:end - sz] = buf[rest:end]
            buf[end - sz:end] = b"\x00" * sz
            sizeofcmds -= sz
            ncmds -= 1
            struct.pack_into("<II", buf, base + 16, ncmds, sizeofcmds)
            removed += 1
            break
        p += sz
    return removed, blob


def main():
    src, dst = sys.argv[1], sys.argv[2]
    zin = zipfile.ZipFile(src)
    names = zin.namelist()
    app = [n.split("/")[1] for n in names if n.startswith("Payload/") and n.count("/") > 1][0]
    exe_path = None
    for n in names:
        if n.startswith("Payload/%s/" % app) and n.count("/") == 2 and not n.endswith("/"):
            base = n.rsplit("/", 1)[1]
            if base == app or base.lower().startswith(app.lower()):
                exe_path = n
    import plistlib
    info = plistlib.loads(zin.read("Payload/%s/Info.plist" % app))
    exe_path = "Payload/%s/%s" % (app, info["CFBundleExecutable"])
    exe = bytearray(zin.read(exe_path))

    total = 0
    for o, sz in slices(bytes(exe)):
        n, blob = strip_slice(exe, o, sz)
        total += n
        if blob:
            off, ln = blob
            magic = struct.unpack(">I", exe[off:off + 4])[0]
            exe[off:off + 4] = b"\x00\x00\x00\x00"
            print("  slice@%d: 移除 LC_CODE_SIGNATURE，blob off=%d len=%d magic=0x%08x -> 置零"
                  % (o, off, ln, magic))

    print("  共移除 %d 个 LC_CODE_SIGNATURE" % total)

    with zipfile.ZipFile(dst, "w", zipfile.ZIP_DEFLATED) as zo:
        for n in names:
            data = bytes(exe) if n == exe_path else zin.read(n)
            zo.writestr(n, data)
    print("[ok]", dst, os.path.getsize(dst), "B")


if __name__ == "__main__":
    main()