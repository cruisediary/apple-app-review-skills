#!/usr/bin/env bash
# uninstall.sh — apple-app-review-skills uninstaller
# Removes the skills, agents, and commands that install.sh recorded in its manifest,
# plus files recognisable as coming from installs that predate the manifest.

set -e

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# shellcheck source=scripts/common.sh
source "$REPO_DIR/scripts/common.sh"

usage() {
  echo "Usage: bash uninstall.sh [--project] [--dry-run]"
  echo "  --project  remove from .claude/ of the current git repository"
  echo "  --dry-run  show what would be removed without deleting anything"
  echo "  --help     show this help"
}

# --- Parse flags ---
PROJECT_MODE=false
DRY_RUN=false

for arg in "$@"; do
  case "$arg" in
    --project) PROJECT_MODE=true ;;
    --dry-run) DRY_RUN=true ;;
    -h|--help) usage; exit 0 ;;
    *) echo -e "${RED}Error:${NC} unknown option: $arg" >&2; usage >&2; exit 1 ;;
  esac
done

# --- Resolve TARGET_DIR ---
if [ "$PROJECT_MODE" = true ]; then
  if ! git -C "$(pwd)" rev-parse --git-dir > /dev/null 2>&1; then
    echo -e "${RED}Error:${NC} --project requires a git repository at the current directory."
    echo "cd to your iOS app repo root first, then re-run:"
    echo "  bash path/to/uninstall.sh --project"
    exit 1
  fi
  TARGET_DIR="$(pwd)/.claude"
  MODE_LABEL="project-level ($(pwd)/.claude/)"
else
  TARGET_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
  MODE_LABEL="user-level ($TARGET_DIR/)"
fi

echo ""
echo -e "${BLUE}apple-app-review-skills uninstaller${NC}"
echo "======================================="
echo -e "  Mode: ${BLUE}${MODE_LABEL}${NC}"
[ "$DRY_RUN" = true ] && echo -e "  ${YELLOW}Dry run — no files will be deleted${NC}"
echo ""

if [ ! -d "$TARGET_DIR" ]; then
  echo -e "${YELLOW}Nothing to do:${NC} $TARGET_DIR does not exist."
  exit 0
fi

REMOVED=0
KEPT=0

remove_path() {
  local rel="$1"
  [ -e "$TARGET_DIR/$rel" ] || return 0
  if [ "$DRY_RUN" = true ]; then
    echo -e "  ${BLUE}dry${NC}   $rel"
  else
    rm -rf "${TARGET_DIR:?}/$rel"
    echo -e "  ${GREEN}rm${NC}    $rel"
  fi
  REMOVED=$((REMOVED + 1))
}

# --- Files recorded by install.sh ---
echo "Removing installed files..."
if [ -f "$(manifest_path)" ]; then
  while IFS= read -r rel; do
    if valid_entry "$rel"; then
      remove_path "$rel"
    fi
  done < "$(manifest_path)"
fi

# --- Files from installs that predate the manifest ---
LEGACY_SKILLS="$(legacy_skill_paths)"
if [ -n "$LEGACY_SKILLS" ]; then
  while IFS= read -r rel; do
    remove_path "$rel"
  done <<< "$LEGACY_SKILLS"
fi

for src in "$REPO_DIR/agents"/*.md "$REPO_DIR/commands"/*.md; do
  [ -f "$src" ] || continue
  rel="$(basename "$(dirname "$src")")/$(basename "$src")"
  if in_manifest "$rel" || [ ! -e "$TARGET_DIR/$rel" ]; then
    continue
  fi
  if is_repo_copy "$src" "$TARGET_DIR/$rel"; then
    remove_path "$rel"
  else
    echo -e "  ${YELLOW}keep${NC}  $rel (not installed by this project)"
    KEPT=$((KEPT + 1))
  fi
done

if [ "$DRY_RUN" = false ]; then
  rm -f "$(manifest_path)"
  remove_empty_category_dirs
  for dir in skills agents commands; do
    rmdir "$TARGET_DIR/$dir" 2>/dev/null || true
  done
fi

echo ""
echo "======================================="
[ "$DRY_RUN" = true ] && echo -e "${YELLOW}Dry run complete — nothing was deleted.${NC}" || echo -e "${GREEN}Done!${NC}"
echo ""
echo -e "  Mode:    ${BLUE}${MODE_LABEL}${NC}"
[ "$DRY_RUN" = false ] && echo -e "  Removed: ${GREEN}$REMOVED${NC}"
[ "$DRY_RUN" = true  ] && echo -e "  Would remove: ${BLUE}$REMOVED${NC}"
[ "$KEPT" -gt 0 ] && echo -e "  Kept:    ${YELLOW}$KEPT${NC}"
echo ""
