#!/usr/bin/env bash
# install.sh — apple-app-review-skills installer
# Copies all skills and agents to ~/.claude/ (user-level) or ./.claude/ (project-level)
# Skills follow the agentskills.io specification (https://agentskills.io/specification):
# each skill is a directory containing SKILL.md with YAML frontmatter.

set -e

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

if [ ! -f "$REPO_DIR/scripts/common.sh" ]; then
  echo -e "${RED}Error:${NC} install.sh must be run from a clone of the repository:"
  echo "  git clone https://github.com/cruisediary/apple-app-review-skills.git"
  echo "  bash apple-app-review-skills/install.sh"
  exit 1
fi
# shellcheck source=scripts/common.sh
source "$REPO_DIR/scripts/common.sh"

usage() {
  echo "Usage: bash install.sh [--project] [--update]"
  echo "  --project          install into .claude/ of the current git repository"
  echo "  --update, --force  overwrite existing files and clean up older installs"
  echo "  --help             show this help"
}

# --- Parse flags ---
PROJECT_MODE=false
FORCE_MODE=false

for arg in "$@"; do
  case "$arg" in
    --project)        PROJECT_MODE=true ;;
    --force|--update) FORCE_MODE=true ;;
    -h|--help)        usage; exit 0 ;;
    *) echo -e "${RED}Error:${NC} unknown option: $arg" >&2; usage >&2; exit 1 ;;
  esac
done

# --- Resolve TARGET_DIR ---
if [ "$PROJECT_MODE" = true ]; then
  if ! git -C "$(pwd)" rev-parse --git-dir > /dev/null 2>&1; then
    echo -e "${RED}Error:${NC} --project requires a git repository at the current directory."
    echo "cd to your iOS app repo root first, then re-run:"
    echo "  bash path/to/install.sh --project"
    exit 1
  fi
  TARGET_DIR="$(pwd)/.claude"
  MODE_LABEL="project-level ($(pwd)/.claude/)"
else
  TARGET_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
  MODE_LABEL="user-level ($TARGET_DIR/)"
fi

echo ""
echo -e "${BLUE}apple-app-review-skills installer${NC}"
echo "======================================="
echo -e "  Mode: ${BLUE}${MODE_LABEL}${NC}"
echo ""

# --- Validate target ---
if [ "$PROJECT_MODE" = false ] && [ ! -d "$TARGET_DIR" ]; then
  echo -e "${RED}Error:${NC} Claude config directory not found: $TARGET_DIR"
  if [ -n "$CLAUDE_CONFIG_DIR" ]; then
    echo "CLAUDE_CONFIG_DIR is set to '$CLAUDE_CONFIG_DIR' but the directory does not exist."
  else
    echo "Please install Claude Code first: https://docs.anthropic.com/claude-code"
    echo "Or set CLAUDE_CONFIG_DIR to point to your Claude config directory."
  fi
  exit 1
fi

# --- Create target directories ---
mkdir -p "$TARGET_DIR/skills"
mkdir -p "$TARGET_DIR/agents"
mkdir -p "$TARGET_DIR/commands"

SKILLS_INSTALLED=0
AGENTS_INSTALLED=0
COMMANDS_INSTALLED=0
SKIPPED=0

# Returns 1 when the file is skipped, so call it from an `if`: a bare call would
# end the script under `set -e`.
install_file() {
  local src="$1"
  local rel="$2"
  local dst="$TARGET_DIR/$rel"
  if [ "$FORCE_MODE" = true ] || [ ! -e "$dst" ]; then
    cp "$src" "$dst"
    record_installed "$rel"
    echo -e "  ${GREEN}ok${NC}    $(basename "$dst")"
    return 0
  fi
  echo -e "  ${YELLOW}skip${NC}  $(basename "$dst") (already exists — use --update to overwrite)"
  SKIPPED=$((SKIPPED + 1))
  return 1
}

# --- Clean up skills from older installs ---
OUTDATED=false
LEGACY_SKILLS="$(legacy_skill_paths)"
if [ -n "$LEGACY_SKILLS" ]; then
  if [ "$FORCE_MODE" = true ]; then
    echo "Removing skills from the old layout..."
    while IFS= read -r rel; do
      rm -rf "${TARGET_DIR:?}/$rel"
      echo -e "  ${GREEN}rm${NC}    $rel"
    done <<< "$LEGACY_SKILLS"
    remove_empty_category_dirs
    echo ""
  else
    OUTDATED=true
  fi
fi

# --- Install skills ---
# Installed flat: Claude Code only discovers skills/<name>/SKILL.md, not the
# skills/<category>/<name>/SKILL.md layout used in this repo.
echo "Installing skills..."
for category in $CATEGORIES; do
  for skill_dir in "$REPO_DIR/skills/$category"/*/; do
    [ -d "$skill_dir" ] || continue
    skill_name="$(basename "$skill_dir")"
    dst_skill="$TARGET_DIR/skills/$skill_name"
    if [ "$FORCE_MODE" = true ] || [ ! -e "$dst_skill" ]; then
      rm -rf "$dst_skill"
      # No trailing slash on the source: BSD cp would copy only its contents.
      cp -r "${skill_dir%/}" "$dst_skill"
      record_installed "skills/$skill_name"
      echo -e "  ${GREEN}ok${NC}    $skill_name/"
      SKILLS_INSTALLED=$((SKILLS_INSTALLED + 1))
    else
      echo -e "  ${YELLOW}skip${NC}  $skill_name/ (already exists — use --update to overwrite)"
      SKIPPED=$((SKIPPED + 1))
    fi
  done
done

echo ""
echo "Installing agents..."
for agent_file in "$REPO_DIR/agents"/*.md; do
  [ -f "$agent_file" ] || continue
  rel="agents/$(basename "$agent_file")"
  if install_file "$agent_file" "$rel"; then
    AGENTS_INSTALLED=$((AGENTS_INSTALLED + 1))
  elif [ "$(head -1 "$TARGET_DIR/$rel")" != "---" ]; then
    # Without frontmatter Claude Code cannot load it as a subagent.
    OUTDATED=true
  fi
done

echo ""
echo "Installing commands..."
for cmd_file in "$REPO_DIR/commands"/*.md; do
  [ -f "$cmd_file" ] || continue
  if install_file "$cmd_file" "commands/$(basename "$cmd_file")"; then
    COMMANDS_INSTALLED=$((COMMANDS_INSTALLED + 1))
  fi
done

echo ""
echo "======================================="
echo -e "${GREEN}Done!${NC}"
echo ""
echo -e "  Mode:             ${BLUE}${MODE_LABEL}${NC}"
echo -e "  Skills installed: ${GREEN}$SKILLS_INSTALLED${NC}"
echo -e "  Agents installed: ${GREEN}$AGENTS_INSTALLED${NC}"
echo -e "  Commands installed: ${GREEN}$COMMANDS_INSTALLED${NC}"
[ "$SKIPPED" -gt 0 ] && echo -e "  Skipped (existing): ${YELLOW}$SKIPPED${NC} — re-run with --update to overwrite"
if [ "$OUTDATED" = true ]; then
  echo ""
  echo -e "  ${YELLOW}Warning:${NC} files from an older version were found. The slash commands need the"
  echo "  current agents, so re-run with --update to replace them."
fi
echo ""
if [ "$PROJECT_MODE" = true ]; then
  echo "To share with your team:"
  echo "  git add .claude/ && git commit -m 'chore: add app-review-skills'"
  echo ""
fi
echo "Usage in Claude Code:"
echo "  /appstore-full-audit        — full pre-submission audit"
echo "  /ipad-audit                 — iPad layout check"
echo "  /permission-audit           — permissions check"
echo "  /ugc-safety-audit           — UGC report/block check"
echo "  /privacy-audit              — privacy compliance check"
echo ""
echo "Enable natural language triggers (e.g. 'check my app before App Store submission'):"
echo "  Add the contents of CLAUDE.md.example to your project's CLAUDE.md"
echo "  cat $REPO_DIR/CLAUDE.md.example"
echo ""
