# led.dazit.top 部署说明

LED 钢结构绘图工具的官网和在线升级站点部署在 Cloudflare Pages。Pages Functions 把 `/api/v1` 和子路径转发至独立 Worker。

## 目录结构

```
frontend/site/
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
- `frontend/flutter_app/lib/services/updater.dart` —— 升级逻辑（`dart:io` HttpClient，零依赖）
- `frontend/flutter_app/lib/main.dart` —— 启动检测 + 标题栏「检查更新」按钮 + 弹窗
- 本地版本号常量：`main.dart` 里的 `kAppVersion`，发版时同步更新

## 发版流程

每次发布新版本时：

1. 更新 `frontend/flutter_app/pubspec.yaml` 的 `version: x.y.z+build`
2. 更新 `frontend/flutter_app/lib/main.dart` 的 `const String kAppVersion = 'x.y.z'`
3. 构建安装包：
   - Windows：GitHub Actions `windows-installer.yml`，产物为 `LED-Structure-Setup-x.y.z.exe`
   - macOS：本地 `flutter build macos --release` 后打包 DMG，产物为 `LED钢结构绘图工具-x.y.z.dmg`，重命名为 `LED-Structure-x.y.z.dmg`
4. 把新安装包发布到 `dl.dazit.top`，文件名保持 `LED-Structure-Setup-x.y.z.exe` / `LED-Structure-x.y.z.dmg`
5. 更新 `frontend/site/latest.json` 的 `version` 及 `windows.downloadUrl` / `macos.downloadUrl`
6. 重新部署到 Cloudflare Pages

## Cloudflare Pages 部署

现有 Direct Upload 项目为 `led-drawing`。先从 [Admin 仓库](https://github.com/YcWd/ledDrawing-admin) 检出要发布的提交并执行构建，再从本仓库根目录运行。命令需要 Wrangler 4，并使用现有 Cloudflare 项目权限。

```bash
ADMIN_DIST=../ledDrawing-admin/apps/web-ele/dist sh frontend/site/deploy.sh --branch main
```

部署脚本上传官网、Pages Functions 和 Admin 构建产物。后台入口为 `/admin/`，API 请求通过 `/api/v1` 转到 Worker。安装包由 `dl.dazit.top` 提供，`frontend/site/downloads/` 的本地副本不随 Pages 上传。发布安装包先更新下载服务，再更新 `latest.json` 并部署 Pages。需要查看 Worker、D1 和 API 的接续信息时，见[后端仓库](https://github.com/YcWd/ledDrawing-backend)。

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
curl -I https://dl.dazit.top/LED-Structure-Setup-1.3.1.exe
```

## 后续可选增强

- 半自动升级已实现（方案 C）。如需「全自动静默升级」，可改为 Inno Setup 的 `/SILENT` 参数（在 `updater.dart` 的 `install()` 里传参），但会让用户失去确认环节。
- 可增加 macOS 版支持（当前 `updater.dart` 的 `install()` 已对非 Windows 安全降级）。
