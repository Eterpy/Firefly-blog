#!/bin/zsh
set -euo pipefail

# 切换到脚本所在的项目根目录
cd "$(dirname "$0")"

# ======= 配置区 =======
BRANCH="master"
VPS_HOST="${VPS_HOST:-bero89o}"
VPS_SITE_DIR="/opt/1panel/www/sites/blog/index"
SITE_URL="https://blog.eternge.de"
SSH_OPTS=(-o ConnectTimeout=10 -o BatchMode=yes -o StrictHostKeyChecking=yes)
# =====================

COMMIT_MSG="${1:-chore: update $(date +'%Y-%m-%d %H:%M')}"

check_forbidden_files() {
  local file
  local pattern='(^|/)dist(/|$)|(^|/)node_modules(/|$)|(^|/)\.env(\.|$)|\.(pem|key|p12|pfx)$|(^|/)id_(rsa|ed25519)(\.pub)?$|(^|/)\.DS_Store$'
  local bad_files=()
  while IFS= read -r file; do
    [[ -z "$file" ]] && continue
    if [[ "$file" =~ $pattern ]]; then
      bad_files+=("$file")
    fi
  done

  if (( ${#bad_files[@]} > 0 )); then
    echo "❌ 检测到禁止提交的构建产物或敏感文件，已中止："
    printf '   - %s\n' "${bad_files[@]}"
    return 1
  fi
}

check_http_200() {
  local label="$1"
  local url="$2"
  local code
  code=$(curl -sS -L -o /dev/null -w "%{http_code}" --max-time 15 \
    -H "Cache-Control: no-cache" -H "Pragma: no-cache" "$url" || echo "000")
  if [[ "$code" != "200" ]]; then
    echo "❌ ${label}验收失败：${url}（HTTP ${code}）"
    return 1
  fi
  echo "✅ ${label}正常：${url}（HTTP ${code}）"
}

echo "[1/6] 检查分支与本地运行环境..."
for cmd in git node pnpm rsync ssh curl; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "❌ 缺少必需命令：$cmd"
    exit 1
  fi
done

current_branch=$(git rev-parse --abbrev-ref HEAD)
if [[ "$current_branch" != "$BRANCH" ]]; then
  echo "❌ 当前不在 $BRANCH 分支（当前为 $current_branch），请先切换分支。"
  exit 1
fi

PNPM_CURRENT=$(pnpm -v)
node --input-type=module - "$PNPM_CURRENT" <<'EOF'
import fs from "node:fs";
const pkg = JSON.parse(fs.readFileSync("package.json", "utf8"));

const parseVer = (v) => {
  const m = String(v).trim().replace(/^v/, "").match(/^(\d+)\.(\d+)\.(\d+)/);
  if (!m) return null;
  return [Number(m[1]), Number(m[2]), Number(m[3])];
};
const cmp = (a, b) => (a[0] - b[0]) || (a[1] - b[1]) || (a[2] - b[2]);
const satisfies = (cur, range) =>
  String(range).trim().split(/\s+/).every((part) => {
    const m = part.match(/^(>=|<=|>|<|\^|~|=)?(\d+\.\d+\.\d+)$/);
    if (!m) return false;
    const op = m[1] || "=";
    const target = parseVer(m[2]);
    const c = cmp(cur, target);
    if (op === ">=") return c >= 0;
    if (op === "<=") return c <= 0;
    if (op === ">") return c > 0;
    if (op === "<") return c < 0;
    if (op === "=") return c === 0;
    if (op === "^") return c >= 0 && cur[0] === target[0];
    if (op === "~") return c >= 0 && cur[0] === target[0] && cur[1] === target[1];
    return false;
  });

const curNode = parseVer(process.versions.node);
const reqNode = pkg.engines?.node;
if (!reqNode || !curNode || !satisfies(curNode, reqNode)) {
  console.error(`❌ Node.js 版本不满足要求：当前 v${process.versions.node}，package.json 要求 ${reqNode}`);
  process.exit(1);
}

const pm = String(pkg.packageManager || "");
const pmMatch = pm.match(/^pnpm@(\d+\.\d+\.\d+)/);
const curPnpm = process.argv[2]?.trim();
if (!pmMatch || curPnpm !== pmMatch[1]) {
  console.error(`❌ pnpm 版本不匹配：当前 ${curPnpm}，package.json 要求 pnpm@${pmMatch ? pmMatch[1] : "(未声明)"}`);
  process.exit(1);
}

console.log(`✅ 环境校验通过：Node v${process.versions.node} (${reqNode})，pnpm ${curPnpm}`);
EOF

echo "[2/6] 检查 VPS SSH 连接、非 root 身份及目标目录写入权限..."
if ! remote_user=$(ssh "${SSH_OPTS[@]}" "$VPS_HOST" 'id -un'); then
  echo "❌ 无法通过 SSH 连接 $VPS_HOST（请检查网络、~/.ssh/known_hosts 指纹及免交互密钥配置）。"
  exit 1
fi

if [[ "$remote_user" == "root" ]]; then
  echo "❌ 禁止使用 root 用户发布，请将 SSH 别名 $VPS_HOST 配置为非 root 用户。"
  exit 1
fi

if ! ssh "${SSH_OPTS[@]}" "$VPS_HOST" "test -d '$VPS_SITE_DIR' && test -w '$VPS_SITE_DIR'"; then
  echo "❌ 远程目录不可用或无写入权限：${remote_user}@${VPS_HOST}:${VPS_SITE_DIR}"
  exit 1
fi
echo "✅ SSH 与目标目录校验通过（用户：${remote_user}）"

echo "[3/6] 安装依赖并执行本地静态构建..."
pnpm install --frozen-lockfile
pnpm build

if [[ ! -s "dist/index.html" ]]; then
  echo "❌ 构建产物异常：未找到有效的 dist/index.html，已中止发布。"
  exit 1
fi

echo "[4/6] 检查待提交变更并同步至 GitHub ($BRANCH)..."
status_raw=$(git -c core.quotepath=false status --porcelain -uall)
if [[ -n "$status_raw" ]]; then
  echo "以下为待提交变更清单："
  git -c core.quotepath=false status --short -uall
  echo ""

  # 扫描所有实际变更文件（含已暂存、未暂存与未跟踪文件）
  printf '%s\n' "$status_raw" | sed -E 's/^...//; s/.* -> //' | check_forbidden_files

  echo "本次提交信息：$COMMIT_MSG"
  read -r "confirm?确认提交并推送以上变更？[y/N] "
  if [[ "$confirm" != [yY] ]]; then
    echo "ℹ️ 已取消提交与发布。"
    exit 1
  fi

  git add -A
  # 暂存后二次兜底检查
  if ! git -c core.quotepath=false diff --cached --name-only | check_forbidden_files; then
    git reset >/dev/null
    exit 1
  fi
  git commit -m "$COMMIT_MSG"
else
  echo "ℹ️ 工作区无新改动，跳过 commit。"
fi

# 即使无新改动，也要确保本地提交与远端一致并成功推送
if ! git fetch origin "$BRANCH"; then
  echo "❌ 无法拉取远端分支状态（origin/$BRANCH），已禁止发布。"
  exit 1
fi

behind_count=$(git rev-list --count "$BRANCH..origin/$BRANCH")
if (( behind_count > 0 )); then
  echo "❌ 本地 $BRANCH 落后 origin/$BRANCH 共 ${behind_count} 个提交，请先同步后再发布。"
  exit 1
fi

ahead_count=$(git rev-list --count "origin/$BRANCH..$BRANCH")
if (( ahead_count > 0 )); then
  echo "正在推送 ${ahead_count} 个本地提交到 origin/$BRANCH..."
  if ! git push origin "$BRANCH"; then
    echo "❌ Git 推送失败，已禁止发布到 VPS。"
    exit 1
  fi
  echo "✅ Git 推送成功。"
else
  echo "✅ 本地与 origin/$BRANCH 已同步。"
fi

echo "[5/6] 通过 rsync 增量同步 dist/ 到 VPS (${VPS_HOST}:${VPS_SITE_DIR}/)..."
RSYNC_SSH="ssh ${(j: :)SSH_OPTS}"
if ! rsync -avz --delay-updates --delete-delay \
  --chmod=Du=rwx,Dg=rx,Do=rx,Fu=rw,Fg=r,Fo=r \
  --exclude='.DS_Store' \
  --exclude='._*' \
  --exclude='.Spotlight-V100' \
  --exclude='.Trashes' \
  -e "$RSYNC_SSH" \
  dist/ "${VPS_HOST}:${VPS_SITE_DIR%/}/"; then
  echo "❌ rsync 同步失败！源码已推送至 GitHub，请排查网络或权限问题后直接重新执行 ./deploy-mac.sh 重试发布。"
  exit 1
fi

echo "[6/6] 验证线上站点可访问性..."
verify_failed=0
check_http_200 "首页" "${SITE_URL}/" || verify_failed=1

posts=(dist/posts/**/index.html(N))
if (( ${#posts[@]} > 0 )); then
  post_rel="${posts[1]#dist/}"
  post_url="${SITE_URL}/${post_rel%index.html}"
  check_http_200 "文章页" "$post_url" || verify_failed=1
else
  echo "ℹ️ 未检测到文章页面，跳过文章验收。"
fi

assets=(dist/_astro/*.(css|js)(N))
if (( ${#assets[@]} > 0 )); then
  asset_url="${SITE_URL}/${assets[1]#dist/}"
  check_http_200 "静态资源" "$asset_url" || verify_failed=1
else
  echo "ℹ️ 未检测到 _astro 静态资源，跳过静态资源验收。"
fi

if (( verify_failed != 0 )); then
  echo "❌ 线上验收未全部通过，请检查 OpenResty 配置、Cloudflare Tunnel 或站点文件同步状态。"
  exit 1
fi

echo "🎉 全部完成！博客已发布并验收通过：${SITE_URL}/"
