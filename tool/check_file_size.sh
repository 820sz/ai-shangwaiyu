#!/usr/bin/env bash
# ReadFlow · 提交前文件大小闸门（tidy §3）
#
# 为什么：单个文件超过约 5,000 token（字节数 ÷ 4 ≈ 20,000 字节）后，agent
# 改一次就要读一大坨，容易改东忘西。提交时拦住，要求按功能拆成几个文件。
#
# 用法：
#   bash tool/check_file_size.sh           # 查暂存区（.git/hooks/pre-commit 调的就是这个）
#   bash tool/check_file_size.sh --all     # 查所有已跟踪文件（体检用，不拦提交；有超标仍返回 1）
#   MAX_BYTES=40000 bash tool/check_file_size.sh   # 临时改阈值
#
# 退出码：0 = 通过；1 = 有文件超标；不在 git 仓库里时静默通过。
#
# 跳过（agent 不会去读、或本就该很大）：
#   pubspec.lock、*.g.dart、*.freezed.dart、build/**、.dart_tool/**、mapping.txt、
#   二进制/媒体（图片、音视频、安装包/压缩包/PDF/字体/签名文件）、
#   assets/data/**（App 自带词频/词表数据）、*.pbxproj/*.xib/*.storyboard（IDE 维护的
#   平台工程文件）、AGENTS.md、本脚本自身。
#   _archive/**（归档，不拆）、docs/0[1-4]-*/**（历史时间区归档，只移动不拆）。
#
# 只拦「新增文件」(git status A)：历史遗留的大文件被修改不拦（否则没人敢动老代码），
# 但新写的文件必须从一开始就拆小。
set -u

MAX_BYTES="${MAX_BYTES:-20000}"
MAX_TOKENS=$((MAX_BYTES / 4))

ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || {
  echo "[file-size] 不在 git 仓库里，跳过" >&2
  exit 0
}
cd "$ROOT" || exit 1

skip() {
  case "$1" in
    pubspec.lock | */pubspec.lock) return 0 ;;
    AGENTS.md | */AGENTS.md) return 0 ;;
    tool/check_file_size.sh) return 0 ;;
    mapping.txt | */mapping.txt) return 0 ;;
    *.g.dart | *.freezed.dart) return 0 ;;
    build/* | */build/* | .dart_tool/* | */.dart_tool/*) return 0 ;;
    assets/data/* | */assets/data/*) return 0 ;;
    _archive/* | */_archive/*) return 0 ;;
    docs/0[1-4]-*) return 0 ;;
    *.pbxproj | *.xib | *.storyboard) return 0 ;;
    *.png | *.jpg | *.jpeg | *.webp | *.gif | *.ico | *.bmp) return 0 ;;
    *.mp4 | *.mp3 | *.wav | *.m4a | *.aac | *.ogg) return 0 ;;
    *.apk | *.aab | *.jar | *.zip | *.pdf | *.keystore | *.jks) return 0 ;;
    *.ttf | *.otf | *.woff | *.woff2) return 0 ;;
  esac
  return 1
}

checked=0
bad=0
if [ "${1:-}" = "--all" ]; then
  MODE=all
else
  MODE=staged
fi

report_one() { # $1=路径  $2=字节数
  checked=$((checked + 1))
  [ "$2" -gt "$MAX_BYTES" ] || return 0
  if [ "$bad" -eq 0 ]; then
    echo ""
    if [ "$MODE" = all ]; then
      echo "❌ 全库体检：以下文件超过 $MAX_BYTES 字节（≈$MAX_TOKENS token 上限）"
    else
      echo "❌ 提交被拦下：以下文件超过 $MAX_BYTES 字节（≈$MAX_TOKENS token 上限）"
    fi
  fi
  bad=$((bad + 1))
  printf '  %-58s %8d 字节 ≈ %6d token\n' "$1" "$2" "$(( $2 / 4 ))"
}

if [ "$MODE" = all ]; then
  while IFS= read -r -d '' path; do
    skip "$path" && continue
    [ -f "$path" ] || continue
    size=$(wc -c <"$path" 2>/dev/null) || continue
    report_one "$path" "$size"
  done < <(git ls-files -z)
else
  # 只看暂存区里**新增**的文件（读 index blob）；改名/修改历史大文件不拦。
  while IFS= read -r -d '' path; do
    skip "$path" && continue
    size=$(git cat-file -s ":$path" 2>/dev/null) || continue
    report_one "$path" "$size"
  done < <(git diff --cached --name-only -z --diff-filter=A)
fi

if [ "$bad" -eq 0 ]; then
  [ "$checked" -gt 0 ] && echo "[file-size] 通过：$checked 个文件均未超过 $MAX_BYTES 字节（≈$MAX_TOKENS token）"
  exit 0
fi

if [ "$MODE" = all ]; then
  echo "  共 $bad / $checked 个文件超标（历史存量，只列不拆；等到动它们时再按功能拆）。"
else
  echo "  共 $bad / $checked 个文件超标。请按功能拆成几个文件后重新提交。"
  echo "  （确属生成物/素材请加进 tool/check_file_size.sh 的跳过清单，不要拆。）"
fi
exit 1
