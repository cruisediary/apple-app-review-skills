#!/usr/bin/env bash
# common.sh — shared by install.sh and uninstall.sh. Expects REPO_DIR and TARGET_DIR.
# Must stay compatible with bash 3.2 (the macOS system bash).

CATEGORIES="layout permissions ugc privacy quality business metadata"

# Relative paths of everything install.sh copied, one per line.
manifest_path() { echo "$TARGET_DIR/.apple-app-review-skills.manifest"; }

in_manifest() {
  [ -f "$(manifest_path)" ] && grep -qxF -- "$1" "$(manifest_path)"
}

record_installed() {
  in_manifest "$1" || echo "$1" >> "$(manifest_path)"
}

# Only accept skills/<name>, agents/<file>.md and commands/<file>.md, so that a
# damaged manifest can never make uninstall.sh delete anything else.
valid_entry() {
  [[ "$1" =~ ^(skills/[A-Za-z0-9_-]+|(agents|commands)/[A-Za-z0-9_-]+\.md)$ ]]
}

skill_name_of() { sed -n 's/^name:[[:space:]]*//p' "$1" | head -1; }

# True if $2 is a copy of the repo file $1: identical, or a pre-manifest version
# (those start directly with the same "# Title" line, without frontmatter).
is_repo_copy() {
  [ -f "$2" ] || return 1
  cmp -s "$1" "$2" && return 0
  local first
  first="$(head -1 "$2")"
  case "$first" in
    "# "*) [ "$first" = "$(grep -m1 '^# ' "$1")" ] ;;
    *) return 1 ;;
  esac
}

# Print skill paths left by installers that used skills/<category>/. Claude Code
# does not discover skills nested that way. On macOS those installers also wrote
# SKILL.md straight into the category folder.
legacy_skill_paths() {
  local category file name
  for category in $CATEGORIES; do
    file="$TARGET_DIR/skills/$category/SKILL.md"
    if [ -f "$file" ]; then
      name="$(skill_name_of "$file")"
      if [ -n "$name" ] && [ -d "$REPO_DIR/skills/$category/$name" ]; then
        echo "skills/$category/SKILL.md"
      fi
    fi
    for file in "$TARGET_DIR/skills/$category"/*/SKILL.md; do
      [ -f "$file" ] || continue
      name="$(basename "$(dirname "$file")")"
      if [ -d "$REPO_DIR/skills/$category/$name" ] && [ "$(skill_name_of "$file")" = "$name" ]; then
        echo "skills/$category/$name"
      fi
    done
  done
}

remove_empty_category_dirs() {
  local category
  for category in $CATEGORIES; do
    rmdir "$TARGET_DIR/skills/$category" 2>/dev/null || true
  done
}
