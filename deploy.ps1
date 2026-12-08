# 影策（open-ai-canvas）一键部署脚本（Windows / PowerShell）
# 用法：
#   .\deploy.ps1                      # 默认部署到 D:\open-ai-canvas，web 端口 3100
#   .\deploy.ps1 -WebPort 8088        # 自定义宿主机 web 端口
#   .\deploy.ps1 -RepoDir E:\canvas   # 自定义源码目录

[CmdletBinding()]
param(
    [string]$RepoDir = "D:\open-ai-canvas",
    [int]$WebPort = 3100,
    [string]$Upstream = "https://github.com/ddcat-ai/open-ai-canvas.git"
)

$ErrorActionPreference = "Stop"

# 国内直连 GitHub/Docker Hub 常不通，镜像按顺序回退。
$UpstreamMirrors = @(
    $Upstream,
    "https://gh-proxy.com/$Upstream",
    "https://ghfast.top/$Upstream"
)

function Write-Step([string]$msg) { Write-Host "`n==> $msg" -ForegroundColor Cyan }

# ---------- 0. 前置检查 ----------
Write-Step "检查环境"
foreach ($cmd in @("docker", "git")) {
    if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) {
        throw "未找到 $cmd，请先安装 Docker Desktop 与 Git。"
    }
}
docker info --format '{{.ServerVersion}}' *> $null
if ($LASTEXITCODE -ne 0) {
    throw "Docker 引擎未运行，请先启动 Docker Desktop 后重试。"
}

# ---------- 1. 克隆源码 ----------
Write-Step "克隆/更新源码到 $RepoDir"
if (Test-Path "$RepoDir\.git") {
    git -C $RepoDir pull --ff-only
} else {
    $cloned = $false
    foreach ($url in $UpstreamMirrors) {
        Write-Host "尝试源: $url"
        git clone $url $RepoDir
        if ($LASTEXITCODE -eq 0) { $cloned = $true; break }
    }
    if (-not $cloned) { throw "所有镜像源均克隆失败，请检查网络。" }
}

# ---------- 2. 写入 .env ----------
Write-Step "生成 .env（web 端口 $WebPort）"
$envContent = @"
# 由 deploy.ps1 生成；密钥类配置（OIDC、支付等）按需补充。
CANVAS_REGISTRATION_ENABLED=true
CANVAS_CORS_ORIGINS=http://localhost:$WebPort,http://127.0.0.1:$WebPort
CANVAS_WEB_HOST_PORT=$WebPort
GOPROXY=https://goproxy.cn,https://mirrors.aliyun.com/goproxy/,direct
"@
Set-Content -Path "$RepoDir\.env" -Value $envContent -Encoding UTF8

# ---------- 3. 应用修复 ----------
Write-Step "应用 Windows 兼容修复"
# 修复 1：methodDigest 按 LF 归一化，兼容 Windows 检出的 CRLF 嵌入文件。
$sourceGo = "$RepoDir\backend\internal\ecommerceskills\source.go"
if (Test-Path $sourceGo) {
    $text = Get-Content $sourceGo -Raw
    if ($text -notmatch 'ReplaceAll\(string\(content\), "\\r\\n", "\\n"\)') {
        $text = $text -replace '(?s)func methodDigest\(content \[\]byte\) string \{\r?\n\tsum := sha256\.Sum256\(content\)\r?\n\treturn hex\.EncodeToString\(sum\[:\]\)\r?\n\}',
@'
func methodDigest(content []byte) string {
	// Windows 检出可能把嵌入文件写成 CRLF；哈希以 LF 为准，归一化后再摘要。
	normalized := []byte(strings.ReplaceAll(string(content), "\r\n", "\n"))
	sum := sha256.Sum256(normalized)
	return hex.EncodeToString(sum[:])
}
'@
        Set-Content -Path $sourceGo -Value $text -Encoding UTF8 -NoNewline
        Write-Host "已修复 source.go（methodDigest CRLF 归一化）"
    }
}
# 修复 2：把 embed 的电商技能文件统一转成 LF，避免哈希校验 panic。
$skillRoot = "$RepoDir\backend\internal\ecommerceskills"
$targets = @(Get-ChildItem "$skillRoot\licenses\*.txt" -ErrorAction SilentlyContinue) +
           @(Get-ChildItem "$skillRoot\packages" -Recurse -Filter "SKILL.md" -ErrorAction SilentlyContinue)
foreach ($t in $targets) {
    $text = [System.IO.File]::ReadAllText($t.FullName)
    if ($text.Contains("`r`n")) {
        [System.IO.File]::WriteAllText($t.FullName, $text.Replace("`r`n", "`n"))
    }
}
Write-Host "已统一 $($targets.Count) 个嵌入文件为 LF"

# ---------- 4. 镜像加速（可选） ----------
Write-Step "检查 Docker registry 镜像加速"
$daemonPaths = @("C:\ProgramData\Docker\config\daemon.json", "$env:USERPROFILE\.docker\daemon.json")
$mirrorJson = '{"registry-mirrors":["https://docker.m.daocloud.io","https://docker.xuanyuan.me","https://docker.imgdb.de"]}'
foreach ($p in $daemonPaths) {
    $dir = Split-Path $p
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    if (-not (Test-Path $p)) { Set-Content -Path $p -Value $mirrorJson -Encoding UTF8 }
}

# ---------- 5. 构建并启动 ----------
Write-Step "复制 compose 编排并启动容器（首次较慢，约 10-20 分钟）"
Copy-Item "$PSScriptRoot\docker-compose.local.yml" "$RepoDir\docker-compose.local.yml" -Force
docker compose -f "$RepoDir\docker-compose.local.yml" up -d --build
if ($LASTEXITCODE -ne 0) { throw "docker compose up 失败，详见上方日志。" }

# ---------- 6. 健康检查 ----------
Write-Step "等待服务就绪"
$ready = $false
for ($i = 0; $i -lt 30; $i++) {
    Start-Sleep -Seconds 5
    try {
        $r = Invoke-WebRequest -Uri "http://localhost:$WebPort/api/health/ready" -TimeoutSec 5 -UseBasicParsing
        if ($r.StatusCode -eq 200) { $ready = $true; break }
    } catch { }
}
if ($ready) {
    Write-Host "`n部署完成 ✅" -ForegroundColor Green
    Write-Host "访问地址: http://localhost:$WebPort"
    Write-Host "首次登录注册管理员账号；注册完成后建议把 .env 中 CANVAS_REGISTRATION_ENABLED 改为 false 并执行："
    Write-Host "  docker compose -f docker-compose.local.yml up -d"
} else {
    Write-Host "`n容器已启动但健康检查未通过，请执行以下命令查看日志：" -ForegroundColor Yellow
    Write-Host "  docker compose -f docker-compose.local.yml logs backend"
    exit 1
}
