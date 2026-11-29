# led.dazit.top 部署说明

LED 钢结构绘图工具的官网 + 在线升级站点。纯静态，部署到 Cloudflare Pages。

## 目录结构

```
site/
├── index.html                              # 官网首页
├── demo.svg                                # 首页演示图
├── latest.json                             # 升级元数据（版本检测接口）
├── _headers                                # Cloudflare Pages 响应头配置
└── downloads/
    ├── LED-Structure-Setup-1.3.0.exe       # Windows 安装包
    └── LED-Structure-1.3.0.dmg             # macOS 磁盘映像
```

## 在线升级机制（方案 C）

```
Flutter App 启动
  └─ 请求 https://led.dazit.top/latest.json
       ├─ 版本号 <= 本地版本 → 静默忽略
       └─ 版本号 > 本地版本 → 弹窗提示
            └─ 用户点击「下载并更新」
                 ├─ 按平台下载安装包（Windows exe / macOS dmg）
                 └─ 用户确认后拉起安装程序
                      ├─ Windows：运行 Inno Setup 覆盖升级
                      └─ macOS：挂载 DMG 并打开，拖入「应用程序」
```

关键文件：
- `flutter_app/lib/services/updater.dart` —— 升级逻辑（`dart:io` HttpClient，零依赖）
- `flutter_app/lib/main.dart` —— 启动检测 + 标题栏「检查更新」按钮 + 弹窗
- 本地版本号常量：`main.dart` 里的 `kAppVersion`，发版时同步更新

## 发版流程

每次发布新版本时：

1. 更新 `flutter_app/pubspec.yaml` 的 `version: x.y.z+build`
2. 更新 `flutter_app/lib/main.dart` 的 `const String kAppVersion = 'x.y.z'`
3. 构建安装包：
   - Windows：GitHub Actions `windows-installer.yml`，产物为 `LED-Structure-Setup-x.y.z.exe`
   - macOS：本地 `flutter build macos --release` 后打包 DMG，产物为 `LED钢结构绘图工具-x.y.z.dmg`，重命名为 `LED-Structure-x.y.z.dmg`
4. 把新安装包复制到 `site/downloads/`，文件名保持 `LED-Structure-Setup-x.y.z.exe` / `LED-Structure-x.y.z.dmg`
5. 更新 `site/latest.json` 的 `version` 及 `windows.downloadUrl` / `macos.downloadUrl`
6. 重新部署到 Cloudflare Pages

## Cloudflare Pages 部署

### 方式 A：wrangler CLI（推荐，可脚本化）

```bash
npm install -g wrangler
wrangler login
cd site
wrangler pages deploy . --project-name=led-draw
```

### 方式 B：GitHub 集成（自动部署）

1. Cloudflare Dashboard → Workers & Pages → Create → Pages → Connect to Git
2. 选择 `YcWd/ledDrawing` 仓库
3. 构建配置：
   - Build command：留空
   - Build output directory：`site`
4. 保存，每次 push 自动部署

### 绑定自定义域名 led.dazit.top

1. Pages 项目 → Custom domains → Set up a custom domain
2. 输入 `led.dazit.top`，Cloudflare 会给出 CNAME 目标（形如 `<project>.pages.dev`）
3. **到 dazit.top 的 DNS 服务商处**（阿里云/腾讯云等，不在 Cloudflare）添加记录：
   - 记录类型：`CNAME`
   - 主机记录：`led`
   - 记录值：`<project>.pages.dev`
4. 等待 DNS 生效（几分钟到几小时），Cloudflare 自动签发证书

> 注意：因为 DNS 不在 Cloudflare 托管，Pages 的「一键 CNAME」提示会显示为需要手动在外部 DNS 添加，这是正常流程。

## 验证

部署完成后：

```bash
# 官网
curl https://led.dazit.top/
# 升级接口
curl https://led.dazit.top/latest.json
# 安装包下载
curl -I https://led.dazit.top/downloads/LED-Structure-Setup-1.3.0.exe
```

## 后续可选增强

- 半自动升级已实现（方案 C）。如需「全自动静默升级」，可改为 Inno Setup 的 `/SILENT` 参数（在 `updater.dart` 的 `install()` 里传参），但会让用户失去确认环节。
- 可增加 macOS 版支持（当前 `updater.dart` 的 `install()` 已对非 Windows 安全降级）。
