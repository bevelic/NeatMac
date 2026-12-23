#!/usr/bin/env bash
set -eo pipefail

if ! command -v vale >/dev/null 2>&1; then
  echo "Error: vale 未安装或不在 PATH 中。请先执行: brew install vale" >&2
  exit 1
fi

if ! command -v git >/dev/null 2>&1; then
  echo "Error: git 未安装或不在 PATH 中。请先安装 Xcode Command Line Tools: xcode-select --install" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(git -C "$SCRIPT_DIR/.." rev-parse --show-toplevel 2>/dev/null || (cd "$SCRIPT_DIR/.." && pwd))"
CONFIG_PATH="$REPO_ROOT/.vale.ini"
XCSTRINGS_SCRIPT="$REPO_ROOT/scripts/check-xcstrings-vale.py"

if [[ ! -f "$CONFIG_PATH" ]]; then
  echo "Error: 未找到 Vale 配置文件: $CONFIG_PATH" >&2
  exit 1
fi

VALE_FILES=()
XCSTRINGS_FILES=()

classify_file() {
  local target="$1"
  case "$target" in
    *.md|*.txt|*.swift|*.strings)
      VALE_FILES+=("$target")
      ;;
    *.xcstrings)
      XCSTRINGS_FILES+=("$target")
      ;;
  esac
}

if [[ $# -gt 0 ]]; then
  for arg in "$@"; do
    classify_file "$arg"
  done
else
  while IFS= read -r -d '' rel_path; do
    if [[ -n "$rel_path" ]]; then
      classify_file "$REPO_ROOT/$rel_path"
    fi
  done < <(git -C "$REPO_ROOT" diff --cached --name-only -z --diff-filter=ACMR)
fi

if [[ ${#VALE_FILES[@]} -eq 0 && ${#XCSTRINGS_FILES[@]} -eq 0 ]]; then
  exit 0
fi

EXIT_CODE=0

if [[ ${#VALE_FILES[@]} -gt 0 ]]; then
  if ! vale --config="$CONFIG_PATH" "${VALE_FILES[@]}"; then
    EXIT_CODE=1
  fi
fi

if [[ ${#XCSTRINGS_FILES[@]} -gt 0 ]]; then
  if [[ ! -f "$XCSTRINGS_SCRIPT" ]]; then
    echo "Error: 未找到 .xcstrings 检查脚本: $XCSTRINGS_SCRIPT" >&2
    EXIT_CODE=1
  elif ! command -v python3 >/dev/null 2>&1; then
    echo "Error: python3 未安装或不在 PATH 中，无法检查 .xcstrings 文件" >&2
    EXIT_CODE=1
  else
    if ! python3 "$XCSTRINGS_SCRIPT" --config "$CONFIG_PATH" "${XCSTRINGS_FILES[@]}"; then
      EXIT_CODE=1
    fi
  fi
fi

exit "$EXIT_CODE"
