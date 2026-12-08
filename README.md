# 影策（open-ai-canvas）部署仓库

一键部署开源 AI 影视/短剧创作工作台「影策」到本机 Docker。

## 要求

- Windows 10/11 + Docker Desktop（引擎运行中）
- Git
- 磁盘空间 ≥ 15 GB（首次构建镜像）

## 一键部署

```powershell
.\deploy.ps1                # 默认 D:\open-ai-canvas，web 端口 3100
.\deploy.ps1 -WebPort 8088  # 自定义端口
.\deploy.ps1 -RepoDir E:\canvas -WebPort 3000
```

脚本自动完成：克隆源码（多镜像回退）→ 生成 `.env` → 应用 Windows 兼容修复 → 配置 registry 镜像加速 → 构建并启动容器 → 健康检查。

## 部署后

| 事项 | 说明 |
|---|---|
| 访问 | `http://localhost:<端口>`（默认 3100） |
| 首次使用 | 注册第一个管理员账号，然后到「系统渠道」配置模型 API |
| 注册开关 | 注册完管理员后把 `.env` 的 `CANVAS_REGISTRATION_ENABLED` 改回 `false`，`docker compose -f docker-compose.local.yml up -d` 生效 |
| 数据 | SQLite 存于 Docker 卷 `open-ai-canvas_backend-data`，删容器不丢数据 |
| 许可证 | 上游 MIT，可商用；tldraw 引擎需商业 license key，不填则绘图节点回退 excalidraw（MIT） |

## 运维命令（在源码目录）

```powershell
docker compose -f docker-compose.local.yml ps          # 状态
docker compose -f docker-compose.local.yml logs -f     # 日志
docker compose -f docker-compose.local.yml down        # 停止
docker compose -f docker-compose.local.yml up -d       # 启动
```

## 升级上游

```powershell
git -C D:\open-ai-canvas pull --ff-only
docker compose -f D:\open-ai-canvas\docker-compose.local.yml up -d --build
```

## 排障

| 现象 | 处理 |
|---|---|
| apk 装包报 `TLS: unspecified error` | Docker Desktop 的 manual 代理失效所致：清空 `%APPDATA%\Docker\settings-store.json` 的 `OverrideProxyHTTP/OverrideProxyHTTPS` 后重启 Docker |
| 镜像拉取超时 | 脚本已写入 registry-mirrors（daocloud/xuanyuan/imgdb）；仍失败可换镜像源 |
| 后端 panic「电商技能许可校验失败」 | 脚本已内置修复（methodDigest CRLF 归一化 + 嵌入文件 LF 化）；手动部署时需自行应用 |
| 端口被占 | 换 `-WebPort`；注意 3000 常被其他容器占用 |

## 目录说明

- `deploy.ps1` — 一键部署脚本
- `.env.example` — 环境变量模板（脚本会据此生成 `.env`）
- `docker-compose.local.yml` — 本地构建编排（宿主机端口可经 `CANVAS_WEB_HOST_PORT` 覆盖）
