# 27/ 打包仓库说明（三品牌矩阵构建）

本仓库就是 `D:\project\uProject-App\27\` 的原始结构（三个品牌各自双层目录），
GitHub Actions 用矩阵一次构建三个**可直接代签的无签名 IPA**。

| brand | 目录 |
|---|---|
| `main` | `wql-app-main/wql-app-main` |
| `beijixing` | `wql-app-brand-beijixing/wql-app-brand-beijixing` |
| `jiguang` | `wql-app-brand-jiguang/wql-app-brand-jiguang` |

## 产物

```
wql27-ipa-main       → main-unsigned.ipa       + main-arm64-unsigned.ipa
wql27-ipa-beijixing  → beijixing-unsigned.ipa  + beijixing-arm64-unsigned.ipa
wql27-ipa-jiguang    → jiguang-unsigned.ipa    + jiguang-arm64-unsigned.ipa
```

**均为无签名包**：已删除 `_CodeSignature` / `embedded.mobileprovision`，并对每个 Mach-O 执行了
`codesign --remove-signature`（构建里做了硬校验：`codesign -dv` 必须输出 `code object is not signed`）。
这样代签平台（企业证书 / 全能签 / Sideloadly）可以直接签，不会再报“已存在无效签名”。

> 为什么以前失败：Theos 用 `ldid` 预签，`entitlements.plist` 里 `application-identifier` 仍是
> `$(AppIdentifierPrefix)com.cd-rail.zhct` 这种**占位符**，代签的 `codesign --force` 会因此报错。

## 端点

三个包的上传端点已统一改为 `https://udaoshou.com/upload`：

- 内置端点不是明文，而是 **LCG 流加密 + SHA-256 自校验**（`WQLViewController.m` 的 `kEnc` / `kDigest`）。
  本仓库已用同一算法重算密文与摘要，并回解验证通过（`解出 = https://udaoshou.com/upload`，`摘要校验 = True`）。
- `Resources/cover.html`：`H5_URL → https://udaoshou.com/cover/index-login.html`，
  `FALLBACK_ENDPOINT → https://udaoshou.com/upload`。

## 本地构建（macOS）

```bash
cd wql-app-main/wql-app-main
make clean && make package && make ipa     # → WQLApp.ipa
```

## 注意

- 三品牌共用 `CFBundleIdentifier = com.jqkj.app`，**同一台机只能装一个**。
- Cloudflare 免费版：请求体 ≤ 100 MB、源站响应 ≤ 100 s。