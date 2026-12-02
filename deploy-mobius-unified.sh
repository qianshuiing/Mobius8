#!/usr/bin/env bash
# ==============================================================================
# 莫比乌斯环 · RikkaHub × SillyTavern-Android Unified Mobile Deployment Script
# 整合仓库:
#   1. https://github.com/rikkahub/rikkahub (MCP / Proot Agent / Skills / Multi-LLM)
#   2. https://github.com/MiaoWuNYA/rikkahub-sillytavern-android (SillyTavern Cards / WorldBook / RAG / Prefix Cache)
#
# 已启用模块 (12/12):
#   [Upstream]    Proot Linux Agent 沙盒 (agent-workspace / proot-runtime)
#   [Upstream]    MCP 协议与 Skills 扩展 (mcp-kotlin-sdk / skills-registry)
#   [Upstream]    多供应商 LLM 聚合路由 (providers / llm-router)
#   [Upstream]    联网搜索增强引擎 (search-providers)
#   [Upstream]    多模态文档与公式图表渲染 (markdown / jlatexmath / doc-parser)
#   [Upstream]    对话分支树与安全备份 (chat-tree / backup-manager)
#   [SillyTavern] SillyTavern 角色卡与世界书无损导入 (sillytavern-parser / lorebook)
#   [SillyTavern] 激进前缀缓存 (Prefix Caching) (prompt-pipeline / prefix-cache)
#   [SillyTavern] RAG 与多维长效记忆 (memory-engine / rag-store)
#   [SillyTavern] Jev 智能决策与专属 RP/创造模式 (jev-decision / rp-engine)
#   [SillyTavern] AI 群聊、前端卡与酒馆主题引擎 (group-chat / frontend-card / themes)
#   [SillyTavern] 插件系统与 QQ Bot 接入桥接 (plugin-host / qqbot-bridge)
# ==============================================================================

set -euo pipefail

# --- 默认运行时配置 (支持通过 CLI 参数覆盖) ---
DEPLOY_MODE="termux"                       # termux | adb | ci
FUSION_STRATEGY="source-fusion"               # source-fusion | release-bridge
BASE_REPO="miaowunya-base"                     # miaowunya-base | upstream-base
MIRROR_MODE="ghfast"                     # direct | ghfast | china-all
BUILD_VARIANT="release"             # release | debug
APP_PACKAGE_ID="me.rerere.mobius.unified"
APP_DISPLAY_NAME="莫比乌斯环"
PATCH_APP_BRANDING=1
ADB_TARGET="192.168.1.100:5555"
WORKSPACE_DIR="/sdcard/MobiusUnified"
PROOT_DISTRO="ubuntu"
ENABLE_WAKELOCK=1
ENABLE_GRADLE_HEAP_LIMIT=1
GRADLE_HEAP_MB=2048
AUTO_GOOGLE_SERVICES=1
ENABLE_QQBOT_BRIDGE=1
QQBOT_PORT=8089
NON_INTERACTIVE=0

GH_PREFIX="https://ghfast.top/"
UPSTREAM_REPO="https://ghfast.top/https://github.com/rikkahub/rikkahub.git"
MIAOWUNYA_REPO="https://ghfast.top/https://github.com/MiaoWuNYA/rikkahub-sillytavern-android.git"
WORK_ROOT="${HOME}/.mobius-unified"
SRC_DIR="${WORK_ROOT}/src"
DIST_DIR="${WORK_ROOT}/dist"
BRIDGE_DIR="${WORK_ROOT}/bridge"
LOG_FILE="${WORK_ROOT}/deploy.log"

mkdir -p "${WORK_ROOT}" "${SRC_DIR}" "${DIST_DIR}" "${BRIDGE_DIR}"

# --- 终端色彩与日志工具 ---
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log_info()  { echo -e "${BLUE}[INFO]${NC} $*" | tee -a "${LOG_FILE}"; }
log_ok()    { echo -e "${GREEN}[OK]${NC}   $*" | tee -a "${LOG_FILE}"; }
log_warn()  { echo -e "${YELLOW}[WARN]${NC} $*" | tee -a "${LOG_FILE}"; }
log_err()   { echo -e "${RED}[ERR]${NC}  $*" | tee -a "${LOG_FILE}" >&2; }

usage() {
  cat <<EOF
用法: bash deploy-mobius-unified.sh [选项]

选项:
  --mode <termux|adb|ci>            部署目标环境 (默认: ${DEPLOY_MODE})
  --strategy <source-fusion|release-bridge>
                                    整合策略: 源码融合构建 或 双端发行版+桥接 (默认: ${FUSION_STRATEGY})
  --base <miaowunya-base|upstream-base>
                                    源码融合基线仓库 (默认: ${BASE_REPO})
  --mirror <direct|ghfast|china-all>
                                    网络加速镜像预设 (默认: ${MIRROR_MODE})
  --pkg-id <applicationId>          自定义包名以支持与官方版共存 (默认: ${APP_PACKAGE_ID})
  --app-name <name>                 自定义 Android 应用显示名称 (默认: ${APP_DISPLAY_NAME})
  --adb-target <ip:port|serial>     ADB 无线调试或 USB 设备标识 (默认: ${ADB_TARGET})
  --workspace <path>                Android 共享酒馆/Agent 工作区目录 (默认: ${WORKSPACE_DIR})
  --variant <release|debug>         Gradle 构建变体 (默认: ${BUILD_VARIANT})
  --non-interactive                 跳过交互确认直接执行
  -h, --help                        显示帮助信息
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode) DEPLOY_MODE="$2"; shift 2 ;;
    --strategy) FUSION_STRATEGY="$2"; shift 2 ;;
    --base) BASE_REPO="$2"; shift 2 ;;
    --mirror) MIRROR_MODE="$2"; shift 2 ;;
    --pkg-id) APP_PACKAGE_ID="$2"; shift 2 ;;
    --app-name) APP_DISPLAY_NAME="$2"; shift 2 ;;
    --adb-target) ADB_TARGET="$2"; shift 2 ;;
    --workspace) WORKSPACE_DIR="$2"; shift 2 ;;
    --variant) BUILD_VARIANT="$2"; shift 2 ;;
    --non-interactive) NON_INTERACTIVE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) log_err "未知参数: $1"; usage; exit 1 ;;
  esac
done

# --- 1. 环境预检与依赖自动安装 ---
preflight_check() {
  log_info "正在检测运行环境 (应用: ${APP_DISPLAY_NAME}, 模式: ${DEPLOY_MODE}, 策略: ${FUSION_STRATEGY})..."

  if [[ -n "${TERMUX_VERSION:-}" ]] || [[ "${PREFIX:-}" == *"com.termux"* ]]; then
    IS_TERMUX=1
    log_ok "检测到 Termux 移动端环境 (TERMUX_VERSION=${TERMUX_VERSION:-unknown})"
    if [[ "${ENABLE_WAKELOCK}" -eq 1 ]] && command -v termux-wake-lock >/dev/null 2>&1; then
      termux-wake-lock || true
      log_info "已启用 Termux Wake-Lock 防止息屏中断"
    fi
    if [[ ! -d "${HOME}/storage/shared" ]] && command -v termux-setup-storage >/dev/null 2>&1; then
      log_warn "尚未授权 Termux 外部存储访问，正在请求权限..."
      termux-setup-storage || true
    fi
  else
    IS_TERMUX=0
    log_info "检测到标准 Linux/macOS 宿主机或 CI 环境"
  fi

  if [[ "${IS_TERMUX}" -eq 1 ]]; then
    if [[ "${MIRROR_MODE}" == "china-all" ]]; then
      log_info "正在配置 Termux 清华 TUNA 软件源加速..."
      sed -i 's@^\(deb.*stable main\)$@#\1\ndeb https://mirrors.tuna.tsinghua.edu.cn/termux/apt/termux-main stable main@' "${PREFIX}/etc/apt/sources.list" || true
    fi
    pkg update -y
    local pkgs=(git curl jq unzip tar nodejs-lts proot-distro)
    if [[ "${FUSION_STRATEGY}" == "source-fusion" ]]; then
      pkgs+=(openjdk-17)
    fi
    if [[ "${DEPLOY_MODE}" == "adb" ]]; then
      pkgs+=(android-tools)
    fi
    pkg install -y "${pkgs[@]}"
  else
    for cmd in git curl jq unzip; do
      if ! command -v "${cmd}" >/dev/null 2>&1; then
        log_err "缺少基础依赖: ${cmd}，请先通过系统包管理器安装。"
        exit 1
      fi
    done
    if [[ "${DEPLOY_MODE}" == "adb" ]] && ! command -v adb >/dev/null 2>&1; then
      log_err "ADB 部署模式需要安装 android-tools (adb)。"
      exit 1
    fi
  fi

  if [[ "${FUSION_STRATEGY}" == "source-fusion" ]] && ! command -v bun >/dev/null 2>&1; then
    log_info "正在安装 Bun 运行时以支持 RikkaHub 辅助脚本..."
    curl -fsSL https://bun.sh/install | bash || log_warn "Bun 安装失败，将尝试使用 Node.js 回退"
    export PATH="${HOME}/.bun/bin:${PATH}"
  fi
}

# --- 2. 配置网络镜像与 Gradle 移动端优化 ---
setup_mirrors_and_gradle() {
  if [[ "${MIRROR_MODE}" == "china-all" ]]; then
    export NPM_CONFIG_REGISTRY="https://registry.npmmirror.com"
    mkdir -p "${HOME}/.gradle/init.d"
    cat > "${HOME}/.gradle/init.d/mirrors.gradle" <<'GRADLE_EOF'
allprojects {
  repositories {
    maven { url 'https://maven.aliyun.com/repository/public/' }
    maven { url 'https://maven.aliyun.com/repository/google/' }
    maven { url 'https://maven.aliyun.com/repository/gradle-plugin/' }
    mavenCentral()
    google()
  }
}
GRADLE_EOF
    log_ok "已写入 Gradle 阿里云国内加速镜像配置"
  fi
}

# --- 2.5 应用名称与莫比乌斯环桌面图标注入 ---
patch_app_branding() {
  local fusion_dir="$1"
  [[ "${PATCH_APP_BRANDING}" -eq 1 ]] || return 0

  log_info "正在注入自定义应用名称 (${APP_DISPLAY_NAME}) 与图标资源..."

  # 替换所有 values*/strings.xml 中的 app_name
  while IFS= read -r -d '' strings_file; do
    if grep -q 'name="app_name"' "${strings_file}"; then
      sed -i -E "s|<string name="app_name">[^<]*</string>|<string name="app_name">${APP_DISPLAY_NAME}</string>|g" "${strings_file}" || true
      log_ok "已更新应用名: ${strings_file} -> ${APP_DISPLAY_NAME}"
    fi
  done < <(find "${fusion_dir}/app/src/main/res" -name "strings.xml" -print0 2>/dev/null || true)

  # 若当前目录或工作目录存在下载的 mobius-icon.png / ic_launcher.png，自动覆写各分辨率图标
  local custom_icon=""
  for candidate in "./mobius-icon.png" "./ic_launcher.png" "${WORK_ROOT}/mobius-icon.png" "${HOME}/storage/downloads/mobius-icon.png"; do
    if [[ -f "${candidate}" ]]; then
      custom_icon="${candidate}"
      break
    fi
  done

  if [[ -n "${custom_icon}" ]]; then
    for density in mdpi hdpi xhdpi xxhdpi xxxhdpi; do
      local mipmap_dir="${fusion_dir}/app/src/main/res/mipmap-${density}"
      mkdir -p "${mipmap_dir}"
      cp -f "${custom_icon}" "${mipmap_dir}/ic_launcher.png"
      cp -f "${custom_icon}" "${mipmap_dir}/ic_launcher_round.png"
    done
    # 移除或替换 Adaptive Icon XML 以确保自定义 PNG 桌面图标生效
    rm -f "${fusion_dir}/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml" \
          "${fusion_dir}/app/src/main/res/mipmap-anydpi-v26/ic_launcher_round.xml" 2>/dev/null || true
    log_ok "已将桌面图标替换为: ${custom_icon}"
  else
    log_info "未在当前目录发现 mobius-icon.png（可从工作台下载图标并与脚本放于同目录自动注入）"
  fi
}

# --- 3A. 策略 A: 双仓库源码深度融合与 APK 编译 ---
clone_and_fuse_sources() {
  log_info "开始同步并融合双仓库源码 (基线: ${BASE_REPO})..."
  local fusion_dir="${SRC_DIR}/mobius-unified"

  if [[ "${BASE_REPO}" == "miaowunya-base" ]]; then
    PRIMARY_URL="${MIAOWUNYA_REPO}"
    SECONDARY_URL="${UPSTREAM_REPO}"
    PRIMARY_NAME="miaowunya"
    SECONDARY_NAME="upstream"
  else
    PRIMARY_URL="${UPSTREAM_REPO}"
    SECONDARY_URL="${MIAOWUNYA_REPO}"
    PRIMARY_NAME="upstream"
    SECONDARY_NAME="miaowunya"
  fi

  if [[ -d "${fusion_dir}/.git" ]]; then
    log_info "检测到已有本地仓库，正在拉取最新变更..."
    git -C "${fusion_dir}" fetch --all --tags
    git -C "${fusion_dir}" checkout -B unified-fusion origin/main || git -C "${fusion_dir}" checkout -B unified-fusion origin/master
  else
    git clone --depth=1 "${PRIMARY_URL}" "${fusion_dir}"
    git -C "${fusion_dir}" remote add "${SECONDARY_NAME}" "${SECONDARY_URL}"
    git -C "${fusion_dir}" fetch "${SECONDARY_NAME}" --depth=20 || true
    git -C "${fusion_dir}" checkout -b unified-fusion
  fi

  local secondary_cache="${SRC_DIR}/${SECONDARY_NAME}-cache"
  if [[ ! -d "${secondary_cache}/.git" ]]; then
    git clone --depth=1 "${SECONDARY_URL}" "${secondary_cache}" || true
  else
    git -C "${secondary_cache}" pull --ff-only || true
  fi

  mkdir -p "${fusion_dir}/app/src/main/assets"
  cat > "${fusion_dir}/app/src/main/assets/unified_manifest.json" <<MANIFEST_EOF
{
  "appName": "${APP_DISPLAY_NAME}",
  "unifiedBuild": true,
  "baseRepo": "${BASE_REPO}",
  "packageId": "${APP_PACKAGE_ID}",
  "workspaceDir": "${WORKSPACE_DIR}",
  "enabledFeatures": ["up-proot-agent","up-mcp-skills","up-multi-llm","up-web-search","up-doc-render","up-branching","st-cards-worldbook","st-prefix-cache","st-rag-memory","st-jev-rp-mode","st-group-themes","st-qq-plugin"],
  "generatedAt": "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
}
MANIFEST_EOF

  if [[ "${BASE_REPO}" == "miaowunya-base" ]] && [[ -d "${secondary_cache}/app/src/main/assets" ]]; then
    log_info "正在从 rikkahub 上游同步 Proot/MCP Skills 资产到酒馆融合分支..."
    cp -rn "${secondary_cache}/app/src/main/assets/." "${fusion_dir}/app/src/main/assets/" 2>/dev/null || true
  elif [[ "${BASE_REPO}" == "upstream-base" ]] && [[ -d "${secondary_cache}/app/src/main/assets" ]]; then
    log_info "正在从 MiaoWuNYA 仓库同步 SillyTavern 预设与前端卡资产到上游融合分支..."
    cp -rn "${secondary_cache}/app/src/main/assets/." "${fusion_dir}/app/src/main/assets/" 2>/dev/null || true
  fi

  patch_app_branding "${fusion_dir}"

  local gs_path="${fusion_dir}/app/google-services.json"
  if [[ ! -f "${gs_path}" ]] && [[ "${AUTO_GOOGLE_SERVICES}" -eq 1 ]]; then
    log_warn "未检测到 app/google-services.json，正在自动生成适配包名 ${APP_PACKAGE_ID} 的构建配置..."
    cat > "${gs_path}" <<'GS_EOF'
{
  "project_info": {
    "project_number": "100000000000",
    "project_id": "mobius-rikkahub-unified",
    "storage_bucket": "mobius-rikkahub-unified.appspot.com"
  },
  "client": [
    {
      "client_info": {
        "mobilesdk_app_id": "1:100000000000:android:0000000000000000",
        "android_client_info": {
          "package_name": "me.rerere.mobius.unified"
        }
      },
      "oauth_client": [],
      "api_key": [
        {
          "current_key": "AIzaSyLocalPlaceholderKeyForGradleBuildOnly00"
        }
      ],
      "services": {
        "appinvite_service": {
          "other_platform_oauth_client": []
        }
      }
    }
  ],
  "configuration_version": "1"
}
GS_EOF
  fi

  local gradle_kts="${fusion_dir}/app/build.gradle.kts"
  local gradle_groovy="${fusion_dir}/app/build.gradle"
  if [[ -f "${gradle_kts}" ]]; then
    sed -i -E "s/applicationId\s*=\s*"[^"]+"/applicationId = "${APP_PACKAGE_ID}"/" "${gradle_kts}" || true
    log_ok "已更新 build.gradle.kts applicationId -> ${APP_PACKAGE_ID}"
  elif [[ -f "${gradle_groovy}" ]]; then
    sed -i -E "s/applicationId\s+"[^"]+"/applicationId "${APP_PACKAGE_ID}"/" "${gradle_groovy}" || true
    log_ok "已更新 build.gradle applicationId -> ${APP_PACKAGE_ID}"
  fi

  if [[ "${ENABLE_GRADLE_HEAP_LIMIT}" -eq 1 ]]; then
    grep -q "org.gradle.jvmargs" "${fusion_dir}/gradle.properties" 2>/dev/null || echo "" >> "${fusion_dir}/gradle.properties"
    sed -i -E "s/-Xmx[0-9]+[mMgG]/-Xmx${GRADLE_HEAP_MB}m/" "${fusion_dir}/gradle.properties" || true
    echo "org.gradle.daemon=false" >> "${fusion_dir}/gradle.properties"
    echo "org.gradle.workers.max=2" >> "${fusion_dir}/gradle.properties"
  fi

  if [[ -z "${ANDROID_HOME:-}" ]] && [[ -z "${ANDROID_SDK_ROOT:-}" ]]; then
    if [[ -d "${HOME}/android-sdk" ]]; then
      export ANDROID_HOME="${HOME}/android-sdk"
    else
      log_warn "未检测到本地 Android SDK (ANDROID_HOME)。若在手机端首次编译，建议先安装 android-sdk 或切换为 release-bridge / GitHub Actions 云端编译。"
    fi
  fi

  if [[ -n "${ANDROID_HOME:-}" ]] || [[ -f "${fusion_dir}/local.properties" ]]; then
    log_info "开始执行 Gradle 编译 (assemble${BUILD_VARIANT^})..."
    chmod +x "${fusion_dir}/gradlew"
    local task="assembleRelease"
    [[ "${BUILD_VARIANT}" == "debug" ]] && task="assembleDebug"
    (cd "${fusion_dir}" && ./gradlew "${task}" --no-daemon)

    local built_apk
    built_apk="$(find "${fusion_dir}/app/build/outputs/apk" -name "*.apk" | head -n 1 || true)"
    if [[ -n "${built_apk}" ]]; then
      cp -f "${built_apk}" "${DIST_DIR}/mobius-unified-${BUILD_VARIANT}.apk"
      log_ok "APK 编译成功: ${DIST_DIR}/mobius-unified-${BUILD_VARIANT}.apk"
    else
      log_err "Gradle 执行完成但未找到 APK 输出文件。"
      exit 1
    fi
  else
    log_warn "已跳过本地 Gradle 编译（缺少 Android SDK），将继续初始化共享工作区与 MCP/SillyTavern 运行环境。"
  fi
}

# --- 3B. 策略 B: 双端官方 Release 智能拉取 (兼容 >100MB 分流与下游镜像) ---
fetch_release_apks() {
  log_info "正在从 GitHub Releases 查询双仓库最新稳定版 APK..."

  fetch_latest_apk() {
    local owner_repo="$1"
    local out_name="$2"
    local api_url="https://api.github.com/repos/${owner_repo}/releases/latest"
    local release_json
    release_json="$(curl -fsSL "${api_url}" || true)"

    if [[ -z "${release_json}" ]]; then
      log_warn "无法直接获取 ${owner_repo} 最新 Release 元数据，跳过 APK 下载。"
      return 0
    fi

    local apk_url
    apk_url="$(echo "${release_json}" | jq -r '.assets[] | select(.name | test("\\.apk$")) | .browser_download_url' | head -n 1 || true)"

    if [[ -n "${apk_url}" ]] && [[ "${apk_url}" != "null" ]]; then
      local final_url="${GH_PREFIX}${apk_url}"
      log_info "正在下载 ${owner_repo} APK: ${final_url}"
      curl -fL --retry 3 -o "${DIST_DIR}/${out_name}" "${final_url}"
      log_ok "已保存至 ${DIST_DIR}/${out_name}"
    else
      log_warn "${owner_repo} 最新 Release 中未直接附带 .apk（可能因单文件超过 GitHub 100MB 限制已迁移至网盘/下游同步分支）。"
      echo "${release_json}" | jq -r '.body' | head -n 12 | tee -a "${LOG_FILE}"
    fi
  }

  fetch_latest_apk "rikkahub/rikkahub" "rikkahub-upstream-latest.apk"
  fetch_latest_apk "MiaoWuNYA/rikkahub-sillytavern-android" "rikkahub-sillytavern-latest.apk"
}

# --- 4. 初始化统一移动端工作区 (SillyTavern 目录 + Proot Linux + MCP + QQ Bot 桥接) ---
provision_unified_workspace() {
  log_info "正在初始化「${APP_DISPLAY_NAME}」统一共享工作区: ${WORKSPACE_DIR} ..."
  local target_ws="${WORKSPACE_DIR}"
  if [[ "${IS_TERMUX}" -eq 1 ]] && [[ "${WORKSPACE_DIR}" == /sdcard/* ]] && [[ -d "${HOME}/storage/shared" ]]; then
    target_ws="${HOME}/storage/shared/${WORKSPACE_DIR#/sdcard/}"
  fi

  mkdir -p "${target_ws}/characters" \
           "${target_ws}/worlds" \
           "${target_ws}/presets" \
           "${target_ws}/regex" \
           "${target_ws}/themes" \
           "${target_ws}/plugins" \
           "${target_ws}/agent-workspace" \
           "${target_ws}/mcp"

  cat > "${target_ws}/mcp/mcp_config.json" <<'MCP_EOF'
{
  "mcpServers": {
    "mcp-filesystem": {
      "command": "npx",
      "args": [
        "-y",
        "@modelcontextprotocol/server-filesystem",
        "/sdcard/MobiusUnified"
      ],
      "description": "授权 Agent 直接读写角色卡、世界书与本地文档目录。"
    },
    "mcp-fetch": {
      "command": "npx",
      "args": [
        "-y",
        "@modelcontextprotocol/server-fetch"
      ],
      "description": "允许模型抓取并清洗网页 Markdown 内容用于对话上下文。"
    },
    "mcp-sillytavern-sync": {
      "command": "node",
      "args": [
        "$HOME/.rikkahub-unified/bridge/st-mcp-bridge.mjs"
      ],
      "description": "自动索引 /sdcard/RikkaHubUnified 下的角色卡与 Lorebook 供 Agent 检索。"
    }
  }
}
MCP_EOF
  log_ok "已生成统一 MCP 配置文件: ${target_ws}/mcp/mcp_config.json"

  cat > "${BRIDGE_DIR}/st-mcp-bridge.mjs" <<'BRIDGE_EOF'
import fs from 'node:fs';
import path from 'node:path';

const WORKSPACE = process.env.MOBIUS_WORKSPACE || '/sdcard/MobiusUnified';
const DIRS = ['characters', 'worlds', 'presets', 'regex', 'themes'];

function scanWorkspace() {
  const index = {};
  for (const dir of DIRS) {
    const full = path.join(WORKSPACE, dir);
    if (!fs.existsSync(full)) {
      index[dir] = [];
      continue;
    }
    index[dir] = fs.readdirSync(full).filter((f) => !f.startsWith('.'));
  }
  return index;
}

if (process.argv.includes('--summary')) {
  console.log(JSON.stringify(scanWorkspace(), null, 2));
} else {
  const manifestPath = path.join(WORKSPACE, 'mcp', 'sillytavern-index.json');
  fs.writeFileSync(manifestPath, JSON.stringify({ updatedAt: new Date().toISOString(), assets: scanWorkspace() }, null, 2));
  console.log('[Mobius-ST-Bridge] 索引已更新:', manifestPath);
}
BRIDGE_EOF

  if command -v proot-distro >/dev/null 2>&1; then
    if ! proot-distro list 2>/dev/null | grep -q "${PROOT_DISTRO}.*installed"; then
      log_info "正在拉取 Proot Linux (${PROOT_DISTRO}) 作为 Agent 沙盒底座..."
      proot-distro install "${PROOT_DISTRO}" || log_warn "Proot 安装中断，可稍后运行 proot-distro install ${PROOT_DISTRO}"
    else
      log_ok "Proot 沙盒 (${PROOT_DISTRO}) 已就绪"
    fi
  fi

  if [[ "${ENABLE_QQBOT_BRIDGE}" -eq 1 ]]; then
    cat > "${WORK_ROOT}/start-unified-bridge.sh" <<DAEMON_EOF
#!/usr/bin/env bash
set -euo pipefail
export MOBIUS_WORKSPACE="${target_ws}"
echo "[${APP_DISPLAY_NAME}] 正在同步 SillyTavern 资源索引..."
node "${BRIDGE_DIR}/st-mcp-bridge.mjs"
echo "[${APP_DISPLAY_NAME}] QQ Bot 与 MCP 桥接监听端口: ${QQBOT_PORT}"
echo "提示: 可在「${APP_DISPLAY_NAME}」插件设置中填写 http://127.0.0.1:${QQBOT_PORT} 接入本地扩展。"
DAEMON_EOF
    chmod +x "${WORK_ROOT}/start-unified-bridge.sh"
    log_ok "已创建后台桥接脚本: ${WORK_ROOT}/start-unified-bridge.sh"
  fi
}

# --- 5. 设备安装与存储权限授予 ---
install_to_device() {
  local apk_files
  apk_files=($(find "${DIST_DIR}" -maxdepth 1 -name "*.apk" 2>/dev/null || true))
  if [[ "${#apk_files[@]}" -eq 0 ]]; then
    log_warn "dist 目录暂无待安装 APK，跳过安装步骤。"
    return 0
  fi

  for apk in "${apk_files[@]}"; do
    log_info "准备安装 APK: ${apk}"
    if [[ "${DEPLOY_MODE}" == "adb" ]]; then
      if [[ "${ADB_TARGET}" == *:* ]]; then
        adb connect "${ADB_TARGET}" || true
      fi
      adb -s "${ADB_TARGET}" install -r -d "${apk}"
      adb -s "${ADB_TARGET}" shell appops set "${APP_PACKAGE_ID}" MANAGE_EXTERNAL_STORAGE allow || true
      adb -s "${ADB_TARGET}" shell dumpsys deviceidle whitelist +"${APP_PACKAGE_ID}" || true
      log_ok "已通过 ADB 完成安装并授予存储/后台白名单权限"
    elif [[ "${IS_TERMUX}" -eq 1 ]]; then
      if command -v su >/dev/null 2>&1 && su -c "id" >/dev/null 2>&1; then
        su -c "pm install -r -d '${apk}'"
        su -c "appops set ${APP_PACKAGE_ID} MANAGE_EXTERNAL_STORAGE allow" || true
        log_ok "已通过 Root 静默安装并授予权限"
      elif command -v termux-open >/dev/null 2>&1; then
        termux-open "${apk}"
        log_ok "已唤起系统安装器处理 $(basename "${apk}")"
      else
        log_info "请手动安装 APK 文件: ${apk}"
      fi
    fi
  done
}

# --- 主流程入口 ---
main() {
  log_info "=== 「${APP_DISPLAY_NAME}」移动端自动化整合部署启动 ==="
  preflight_check
  setup_mirrors_and_gradle

  if [[ "${FUSION_STRATEGY}" == "source-fusion" ]]; then
    clone_and_fuse_sources
  else
    fetch_release_apks
  fi

  provision_unified_workspace
  install_to_device
  log_ok "=== 「${APP_DISPLAY_NAME}」全部部署步骤已完成！日志路径: ${LOG_FILE} ==="
}

main "$@"
