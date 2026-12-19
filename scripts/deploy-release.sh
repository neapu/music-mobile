#!/usr/bin/env bash
set -euo pipefail

# Neapu Music Mobile — 一键构建 Release 并安装/启动到已连接的 Android & iOS 手机/平板
#
# 用法示例：
#   ./scripts/deploy-release.sh                   # 自动扫描真机，多台设备时交互式选择要安装的设备
#   ./scripts/deploy-release.sh --all             # 跳过交互，一键构建安装到所有已连接真机
#   ./scripts/deploy-release.sh --list            # 仅查看已连接的物理设备
#   ./scripts/deploy-release.sh --android         # 仅筛选已连接的 Android 设备
#   ./scripts/deploy-release.sh --ios             # 仅筛选已连接的 iPhone / iPad
#   ./scripts/deploy-release.sh -d iPad           # 直接部署到名称或 ID 包含 iPad 的设备
#   ./scripts/deploy-release.sh -d iPad -d TB522FU
#   ./scripts/deploy-release.sh --check           # 构建前先执行 flutter analyze & flutter test
#   ./scripts/deploy-release.sh --skip-build      # 跳过编译，直接安装已有 Release 产物
#   ./scripts/deploy-release.sh --no-launch       # 仅安装，不自动启动

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

APP_ID="com.neapu.music"
ANDROID_ACTIVITY="com.neapu.music/.MainActivity"
APK_PATH="${PROJECT_ROOT}/build/app/outputs/flutter-apk/app-release.apk"
IOS_APP_PATH="${PROJECT_ROOT}/build/ios/iphoneos/Runner.app"

PLATFORM_FILTER="all" # all | android | ios
LIST_ONLY=0
SELECT_ALL=0
RUN_CHECKS=0
SKIP_BUILD=0
AUTO_LAUNCH=1
DEVICE_FILTERS=()

RED=$'\033[0;31m'
GREEN=$'\033[0;32m'
YELLOW=$'\033[0;33m'
BLUE=$'\033[0;34m'
BOLD=$'\033[1m'
NC=$'\033[0m'
TAB=$'\t'

log_info()  { echo "${BLUE}[Neapu Deploy]${NC} $*"; }
log_ok()    { echo "${GREEN}[OK]${NC} $*"; }
log_warn()  { echo "${YELLOW}[WARN]${NC} $*"; }
log_error() { echo "${RED}[ERROR]${NC} $*" >&2; }

print_help() {
  cat <<'EOF'
Neapu Music Mobile 一键构建 Release 并安装到真机脚本（Android & iOS 手机/平板）

用法:
  ./scripts/deploy-release.sh [选项]

选项:
  --list                     仅列出当前已连接的物理手机/平板设备
  -a, --all                  跳过交互选择，直接部署到全部符合条件的真机
  --android                  仅筛选 Android 真机
  --ios                      仅筛选 iPhone / iPad 真机
  -d, --device <名称或ID>     按设备名称或 ID 过滤（支持子串匹配，可重复指定）
  --check                    构建前执行 flutter analyze 与 flutter test
  --skip-build               跳过构建，直接使用已有的 Release 产物安装
  --no-launch                安装完成后不自动启动应用
  -h, --help                 显示此帮助信息

示例:
  ./scripts/deploy-release.sh                  # 未指定设备时交互式选择
  ./scripts/deploy-release.sh --all            # 部署到全部已连接真机
  ./scripts/deploy-release.sh --list
  ./scripts/deploy-release.sh --ios -d iPad
  ./scripts/deploy-release.sh -d TB522FU -d iPhone --check
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --list)
      LIST_ONLY=1
      shift
      ;;
    -a|--all)
      SELECT_ALL=1
      shift
      ;;
    --android)
      PLATFORM_FILTER="android"
      shift
      ;;
    --ios)
      PLATFORM_FILTER="ios"
      shift
      ;;
    -d|--device)
      if [[ $# -lt 2 ]]; then
        log_error "参数 $1 缺少设备名称或 ID"
        exit 1
      fi
      DEVICE_FILTERS+=("$2")
      shift 2
      ;;
    --check)
      RUN_CHECKS=1
      shift
      ;;
    --skip-build)
      SKIP_BUILD=1
      shift
      ;;
    --no-launch)
      AUTO_LAUNCH=0
      shift
      ;;
    -h|--help)
      print_help
      exit 0
      ;;
    *)
      log_error "未知参数: $1（使用 --help 查看用法）"
      exit 1
      ;;
  esac
done

for cmd in flutter python3; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    log_error "未找到必需命令: $cmd"
    exit 1
  fi
done

cd "${PROJECT_ROOT}"

log_info "正在扫描已连接的真机设备..."
DEVICES_JSON="$(flutter devices --machine)"

FILTER_CSV=""
if [[ ${#DEVICE_FILTERS[@]} -gt 0 ]]; then
  FILTER_CSV="$(IFS='|'; echo "${DEVICE_FILTERS[*]}")"
fi

PARSED_DEVICES="$(
  PLATFORM_FILTER="${PLATFORM_FILTER}" FILTER_CSV="${FILTER_CSV}" python3 -c '
import json, os, sys

raw = sys.stdin.read().strip()
# flutter devices --machine may emit extra non-JSON prefix lines occasionally
start = raw.find("[")
end = raw.rfind("]")
if start == -1 or end == -1:
    sys.exit(0)

devices = json.loads(raw[start:end + 1])
platform_filter = os.environ.get("PLATFORM_FILTER", "all")
filter_csv = os.environ.get("FILTER_CSV", "")
filters = [f.lower() for f in filter_csv.split("|") if f.strip()]

for d in devices:
    if d.get("emulator", False):
        continue
    if not d.get("isSupported", True):
        continue
    tp = (d.get("targetPlatform") or "").lower()
    if tp.startswith("android"):
        kind = "android"
    elif tp == "ios":
        kind = "ios"
    else:
        continue

    if platform_filter != "all" and kind != platform_filter:
        continue

    dev_id = str(d.get("id") or "")
    name = str(d.get("name") or dev_id)
    sdk = str(d.get("sdk") or "")

    if filters:
        haystack = f"{name} {dev_id}".lower()
        if not any(f in haystack for f in filters):
            continue

    # Tab-separated: kind, id, name, sdk
    print(f"{kind}\t{dev_id}\t{name}\t{sdk}")
' <<< "${DEVICES_JSON}"
)"

if [[ -z "${PARSED_DEVICES}" ]]; then
  log_error "未检测到符合条件的物理手机/平板设备。"
  echo "提示：请确认设备已通过数据线连接（或开启无线调试）、已解锁并信任此电脑，可运行 'flutter devices' 排查。" >&2
  exit 1
fi

ALL_KINDS=()
ALL_IDS=()
ALL_NAMES=()
ALL_SDKS=()

while IFS=$'\t' read -r kind dev_id dev_name dev_sdk; do
  [[ -z "${kind}" ]] && continue
  ALL_KINDS+=("${kind}")
  ALL_IDS+=("${dev_id}")
  ALL_NAMES+=("${dev_name}")
  ALL_SDKS+=("${dev_sdk}")
done <<< "${PARSED_DEVICES}"

TOTAL_DEVICES=${#ALL_IDS[@]}

echo ""
echo "${BOLD}检测到以下已连接的真机设备：${NC}"
for idx in "${!ALL_IDS[@]}"; do
  num=$((idx + 1))
  printf "  [%d] [%-7s] %s (%s) — %s\n" "${num}" "${ALL_KINDS[$idx]}" "${ALL_NAMES[$idx]}" "${ALL_IDS[$idx]}" "${ALL_SDKS[$idx]}"
done
echo ""

if [[ ${LIST_ONLY} -eq 1 ]]; then
  exit 0
fi

SELECTED_INDICES=()
if [[ ${#DEVICE_FILTERS[@]} -gt 0 || ${SELECT_ALL} -eq 1 || ${TOTAL_DEVICES} -eq 1 ]]; then
  for idx in "${!ALL_IDS[@]}"; do
    SELECTED_INDICES+=("${idx}")
  done
  if [[ ${TOTAL_DEVICES} -eq 1 && ${#DEVICE_FILTERS[@]} -eq 0 && ${SELECT_ALL} -eq 0 ]]; then
    log_info "仅检测到 1 台设备，自动选择: ${ALL_NAMES[0]}"
  fi
elif [[ ! -t 0 ]]; then
  log_info "非交互式终端，默认部署到全部 ${TOTAL_DEVICES} 台设备（可使用 -d 指定设备）"
  for idx in "${!ALL_IDS[@]}"; do
    SELECTED_INDICES+=("${idx}")
  done
else
  while true; do
    read -r -p "${BOLD}请选择要安装的设备编号${NC}（多选用空格或逗号分隔，如 1 2；回车或 a 安装全部；q 取消）: " choice || {
      echo ""
      log_info "已取消部署。"
      exit 0
    }
    # Normalize whitespace and full-width/half-width commas
    trimmed="$(echo "${choice}" | tr ',，' '  ' | xargs || true)"
    lower_trimmed="$(echo "${trimmed}" | tr '[:upper:]' '[:lower:]')"

    if [[ -z "${lower_trimmed}" || "${lower_trimmed}" == "a" || "${lower_trimmed}" == "all" ]]; then
      SELECTED_INDICES=()
      for idx in "${!ALL_IDS[@]}"; do
        SELECTED_INDICES+=("${idx}")
      done
      break
    fi

    if [[ "${lower_trimmed}" == "q" || "${lower_trimmed}" == "quit" ]]; then
      log_info "已取消部署。"
      exit 0
    fi

    SELECTED_INDICES=()
    valid=1
    for token in ${trimmed}; do
      if [[ ! "${token}" =~ ^[0-9]+$ ]] || (( token < 1 || token > TOTAL_DEVICES )); then
        log_error "无效编号: '${token}'（请输入 1 到 ${TOTAL_DEVICES} 之间的数字）"
        valid=0
        break
      fi
      zero_idx=$((token - 1))
      already_added=0
      for existing in "${SELECTED_INDICES[@]:-}"; do
        if [[ "${existing}" == "${zero_idx}" ]]; then
          already_added=1
          break
        fi
      done
      if [[ ${already_added} -eq 0 ]]; then
        SELECTED_INDICES+=("${zero_idx}")
      fi
    done

    if [[ ${valid} -eq 1 && ${#SELECTED_INDICES[@]} -gt 0 ]]; then
      break
    fi
  done
fi

ANDROID_IDS=()
ANDROID_NAMES=()
IOS_IDS=()
IOS_NAMES=()

echo ""
echo "${BOLD}已选定部署设备：${NC}"
for idx in "${SELECTED_INDICES[@]}"; do
  kind="${ALL_KINDS[$idx]}"
  dev_id="${ALL_IDS[$idx]}"
  dev_name="${ALL_NAMES[$idx]}"
  dev_sdk="${ALL_SDKS[$idx]}"
  printf "  • [%-7s] %s (%s) — %s\n" "${kind}" "${dev_name}" "${dev_id}" "${dev_sdk}"
  if [[ "${kind}" == "android" ]]; then
    ANDROID_IDS+=("${dev_id}")
    ANDROID_NAMES+=("${dev_name}")
  elif [[ "${kind}" == "ios" ]]; then
    IOS_IDS+=("${dev_id}")
    IOS_NAMES+=("${dev_name}")
  fi
done
echo ""

if [[ ${RUN_CHECKS} -eq 1 ]]; then
  log_info "执行静态分析与单元测试..."
  flutter analyze
  flutter test
  log_ok "静态分析与测试全部通过"
fi

RESULTS=()
FAIL_COUNT=0

# ---------- Android Build & Deploy ----------
if [[ ${#ANDROID_IDS[@]} -gt 0 ]]; then
  if ! command -v adb >/dev/null 2>&1; then
    log_error "未找到 adb 命令，无法安装到 Android 设备。"
    exit 1
  fi

  if [[ ${SKIP_BUILD} -eq 0 ]]; then
    log_info "构建 Android Release APK..."
    flutter build apk --release
    log_ok "Android Release APK 构建完成: ${APK_PATH}"
  else
    if [[ ! -f "${APK_PATH}" ]]; then
      log_error "未找到已有 APK: ${APK_PATH}，请去掉 --skip-build 重新构建。"
      exit 1
    fi
    log_info "跳过构建，使用已有 APK: ${APK_PATH}"
  fi

  for i in "${!ANDROID_IDS[@]}"; do
    dev_id="${ANDROID_IDS[$i]}"
    dev_name="${ANDROID_NAMES[$i]}"
    log_info "正在安装到 Android 设备: ${dev_name} (${dev_id})..."
    if adb -s "${dev_id}" install -r "${APK_PATH}"; then
      if [[ ${AUTO_LAUNCH} -eq 1 ]]; then
        if adb -s "${dev_id}" shell am start -n "${ANDROID_ACTIVITY}" >/dev/null 2>&1; then
          log_ok "${dev_name}: 已安装并启动"
          RESULTS+=("OK${TAB}android${TAB}${dev_name}${TAB}已安装并启动")
        else
          log_warn "${dev_name}: 已安装，但自动启动失败，请手动点开应用"
          RESULTS+=("WARN${TAB}android${TAB}${dev_name}${TAB}已安装（需手动启动）")
        fi
      else
        log_ok "${dev_name}: 已安装"
        RESULTS+=("OK${TAB}android${TAB}${dev_name}${TAB}已安装")
      fi
    else
      log_error "${dev_name}: APK 安装失败"
      RESULTS+=("FAIL${TAB}android${TAB}${dev_name}${TAB}安装失败")
      FAIL_COUNT=$((FAIL_COUNT + 1))
    fi
  done
fi

# ---------- iOS / iPadOS Build & Deploy ----------
if [[ ${#IOS_IDS[@]} -gt 0 ]]; then
  if ! command -v xcrun >/dev/null 2>&1; then
    log_error "未找到 xcrun 命令（需要 macOS + Xcode），无法安装到 iOS/iPadOS 设备。"
    exit 1
  fi

  EFFECTIVE_IOS_APP="${IOS_APP_PATH}"
  if [[ ${SKIP_BUILD} -eq 0 ]]; then
    log_info "构建 iOS/iPadOS Release 签名包..."
    flutter build ios --release
    log_ok "iOS Release 构建完成: ${IOS_APP_PATH}"
  else
    if [[ ! -d "${IOS_APP_PATH}" ]]; then
      log_error "未找到已有 iOS 产物: ${IOS_APP_PATH}，请去掉 --skip-build 重新构建。"
      exit 1
    fi
    log_info "跳过构建，使用已有产物: ${IOS_APP_PATH}"
  fi

  for i in "${!IOS_IDS[@]}"; do
    dev_id="${IOS_IDS[$i]}"
    dev_name="${IOS_NAMES[$i]}"
    log_info "正在安装到 iOS 设备: ${dev_name} (${dev_id})..."

    install_output=""
    install_ok=0
    if install_output="$(xcrun devicectl device install app --device "${dev_id}" "${EFFECTIVE_IOS_APP}" 2>&1)"; then
      install_ok=1
    elif [[ "${install_output}" == *"0xe8008012"* || "${install_output}" == *"provisioning profile"* ]]; then
      log_warn "${dev_name}: 描述文件尚未包含该设备 UDID，正在调用 xcodebuild 自动注册并重新签名..."
      if xcodebuild \
        -workspace "${PROJECT_ROOT}/ios/Runner.xcworkspace" \
        -scheme Runner \
        -configuration Release \
        -destination "id=${dev_id}" \
        -allowProvisioningUpdates \
        -allowProvisioningDeviceRegistration \
        build >/dev/null; then
        # Locate freshly signed Runner.app in DerivedData
        fresh_app="$(ls -dt "${HOME}/Library/Developer/Xcode/DerivedData"/Runner-*/Build/Products/Release-iphoneos/Runner.app 2>/dev/null | head -n 1 || true)"
        if [[ -n "${fresh_app}" && -d "${fresh_app}" ]]; then
          EFFECTIVE_IOS_APP="${fresh_app}"
        fi
        if install_output="$(xcrun devicectl device install app --device "${dev_id}" "${EFFECTIVE_IOS_APP}" 2>&1)"; then
          install_ok=1
        fi
      fi
    fi

    if [[ ${install_ok} -eq 1 ]]; then
      if [[ ${AUTO_LAUNCH} -eq 1 ]]; then
        launch_output=""
        if launch_output="$(xcrun devicectl device process launch --device "${dev_id}" "${APP_ID}" 2>&1)"; then
          log_ok "${dev_name}: 已安装并启动"
          RESULTS+=("OK${TAB}ios${TAB}${dev_name}${TAB}已安装并启动")
        elif [[ "${launch_output}" == *"not been explicitly trusted"* || "${launch_output}" == *"Security"* ]]; then
          log_warn "${dev_name}: 已安装，首次需在「设置 → 通用 → VPN与设备管理」中信任开发者证书后手动打开"
          RESULTS+=("WARN${TAB}ios${TAB}${dev_name}${TAB}已安装（需在系统设置信任证书）")
        else
          log_warn "${dev_name}: 已安装，但自动启动失败（设备可能处于锁屏状态），可解锁后手动打开"
          RESULTS+=("WARN${TAB}ios${TAB}${dev_name}${TAB}已安装（锁屏或需手动启动）")
        fi
      else
        log_ok "${dev_name}: 已安装"
        RESULTS+=("OK${TAB}ios${TAB}${dev_name}${TAB}已安装")
      fi
    else
      log_error "${dev_name}: 安装失败"
      echo "${install_output}" >&2
      RESULTS+=("FAIL${TAB}ios${TAB}${dev_name}${TAB}安装失败")
      FAIL_COUNT=$((FAIL_COUNT + 1))
    fi
  done
fi

echo ""
echo "${BOLD}========== 部署结果汇总 ==========${NC}"
for entry in "${RESULTS[@]}"; do
  IFS=$'\t' read -r status kind name detail <<< "${entry}"
  case "${status}" in
    OK)   printf "  ${GREEN}✓${NC} [%-7s] %-18s %s\n" "${kind}" "${name}" "${detail}" ;;
    WARN) printf "  ${YELLOW}!${NC} [%-7s] %-18s %s\n" "${kind}" "${name}" "${detail}" ;;
    FAIL) printf "  ${RED}✗${NC} [%-7s] %-18s %s\n" "${kind}" "${name}" "${detail}" ;;
  esac
done
echo "${BOLD}==================================${NC}"

if [[ ${FAIL_COUNT} -gt 0 ]]; then
  exit 1
fi
