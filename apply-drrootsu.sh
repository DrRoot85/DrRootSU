#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# DrRootSU Upstream Sync & Rebrand Script
# Reapplies branding, ReZygisk + Treat Wheel, DrRootSU-sui (zygisk-sui),
# Wallhaven config, and README replacements after pulling from upstream/dev.
# ==============================================================================

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$REPO_ROOT"

APP_NAME="DrRootSU"
SUI_NAME="DrRootSU-sui"
SUI_ID="drrootsu_sui"
SUI_REPO="https://github.com/XiaoTong6666/zygisk-sui.git"

TREAT_WHEEL_NAME="Treat Wheel"
TREAT_WHEEL_ID="treat_wheel"
TREAT_WHEEL_REPO="https://github.com/PerformanC/Treat-Wheel-Zygisk.git"

WALLHAVEN_API="https://wallhaven.cc/api/v1/search"

echo "[1/6] Updating APK display name to '${APP_NAME}'..."
while IFS= read -r -d '' file; do
  sed -i -E \
    -e "s|(<string name=\"app_name\"[^>]*>)[^<]*(</string>)|\1${APP_NAME}\2|g" \
    -e "s|FinaSU|${APP_NAME}|g" \
    "$file"
done < <(find . -type f -path "*/res/values*/strings.xml" -print0)

while IFS= read -r -d '' file; do
  sed -i -E \
    -e "s|(manifestPlaceholders\[?\"appName\"\]?\s*=\s*\")[^\"]*(\")|\1${APP_NAME}\2|g" \
    -e "s|(resValue\(\"string\",\s*\"app_name\",\s*\")[^\"]*(\"\))|\1${APP_NAME}\2|g" \
    "$file"
done < <(find . -type f \( -name "build.gradle" -o -name "build.gradle.kts" \) -path "*/manager/*" -print0)

echo "[2/6] Normalizing legacy FolkZygisk labels to DrRootZygisk & integrating Treat Wheel (${TREAT_WHEEL_REPO})..."
# NOTE: this previously renamed to "ReZygisk". AGENTS.md and the manager's already-renamed
# strings/functions (settings_folk_zygisk resource text, showDrRootZygiskRecovery(), the
# userspace/drroot_zygisk/ directory) establish "DrRootZygisk" as the actual product name,
# and no literal "ReZygisk" wire-protocol string exists anywhere in zygiskd or the loader,
# so this is a pure display/identifier normalization with no compat risk to Treat Wheel.
# Process substitution (not a pipe) so a no-match grep exiting 1 does not abort
# the script under `set -euo pipefail`; the rebrand patch itself is excluded so it
# is never rewritten.
while IFS= read -r file; do
    sed -i \
      -e "s/folk_zygisk/drroot_zygisk/g" \
      -e "s/folkZygisk/drRootZygisk/g" \
      -e "s/FolkZygisk/DrRootZygisk/g" \
      -e "s/FOLKZYGISK/DRROOTZYGISK/g" \
      -e "s/folkzygisk/drroot_zygisk/g" \
      -e "s/FlokPatch/ReZygisk/g" \
      -e "s/flokpatch/rezygisk/g" \
      "$file"
done < <(grep -rlI --exclude-dir=".git" --exclude-dir="modules" \
  --exclude="apply-drrootsu.sh" --exclude="update-logo.sh" --exclude="update-readme.sh" \
  --exclude="drrootsu-rebrand.patch" \
  -E "folk_zygisk|folkZygisk|FolkZygisk|FOLKZYGISK|folkzygisk|flokpatch|FlokPatch" . 2>/dev/null)

# Rename any remaining files/dirs that still carry the old token in their name
# (deepest paths first, so renaming a directory doesn't break its children's paths).
# Build-output dirs are pruned and the `git mv` is guarded, so stale untracked
# artifacts (e.g. *.class files from a previous build) can never abort the script
# under `set -e`.
while IFS= read -r -d '' p; do
  d="$(dirname "$p")"; b="$(basename "$p")"
  nb="$(printf '%s' "$b" | sed \
    -e "s/folk_zygisk/drroot_zygisk/g" \
    -e "s/folkZygisk/drRootZygisk/g" \
    -e "s/FolkZygisk/DrRootZygisk/g" \
    -e "s/FOLKZYGISK/DRROOTZYGISK/g" \
    -e "s/folkzygisk/drroot_zygisk/g")"
  [ "$b" != "$nb" ] && git mv "$d/$b" "$d/$nb" || true
done < <(find . -path ./.git -prune -o -path ./modules -prune -o \
  -type d \( -name build -o -name .cxx -o -name .gradle -o -name target \) -prune -o \
  -iname "*folkzygisk*" -print0 2>/dev/null | sort -rz)

add_or_update_submodule() {
  local repo="$1"
  local dir="$2"
  if [ -d "${dir}/.git" ] || [ -f "${dir}/.git" ]; then
    echo "      Updating submodule ${dir}..."
    git submodule update --remote --merge "$dir" || true
  else
    echo "      Adding submodule ${repo} -> ${dir}..."
    mkdir -p "$(dirname "$dir")"
    git submodule add "$repo" "$dir" || true
  fi
}

add_or_update_submodule "$TREAT_WHEEL_REPO" "modules/treat-wheel"
# The module.prop lives under build/ inside the Treat Wheel submodule.
if [ -f "modules/treat-wheel/build/module.prop" ]; then
  sed -i -E \
    -e "s|^id=.*|id=${TREAT_WHEEL_ID}|" \
    -e "s|^name=.*|name=${TREAT_WHEEL_NAME}|" \
    "modules/treat-wheel/build/module.prop"
fi

echo "[3/6] Replacing fina-sui references with ${SUI_NAME} (zygisk-sui)..."
while IFS= read -r file; do
    sed -i -E \
      -e "s|Fina-SUI|${SUI_NAME}|g" \
      -e "s|FinaSUI|${SUI_NAME}|g" \
      -e "s|fina-sui|${SUI_ID}|g" \
      "$file"
done < <(grep -rlI --exclude-dir=".git" --exclude-dir="modules" \
  --exclude="apply-drrootsu.sh" --exclude="update-logo.sh" --exclude="update-readme.sh" \
  --exclude="drrootsu-rebrand.patch" \
  -E "fina-sui|FinaSUI|Fina-SUI" . 2>/dev/null)

add_or_update_submodule "$SUI_REPO" "modules/DrRootSU-sui"
if [ -f "modules/DrRootSU-sui/module.prop" ]; then
  sed -i -E \
    -e "s|^id=.*|id=${SUI_ID}|" \
    -e "s|^name=.*|name=${SUI_NAME}|" \
    "modules/DrRootSU-sui/module.prop"
fi

echo "[4/6] Writing Wallhaven config stub..."
WALLHAVEN_CFG="manager/app/src/main/assets/wallhaven_config.json"
mkdir -p "$(dirname "$WALLHAVEN_CFG")"
cat > "$WALLHAVEN_CFG" <<EOF
{
  "provider": "wallhaven",
  "base_url": "${WALLHAVEN_API}",
  "default_categories": "111",
  "default_purity": "100",
  "default_sorting": "toplist"
}
EOF

echo "[5/6] Updating README branding before ## Credits..."
shopt -s nullglob
readmes=(README*.md)
shopt -u nullglob
for file in "${readmes[@]}"; do
  sed -i -E '1,/^## Credits/ {
    s|finasu-sui|DrRootSU-sui|gi
    s|fina-sui|DrRootSU-sui|gi
    s|flokpatch|ReZygisk|gi
    s|finasu|DrRootSU|gi
  }' "$file"
done

echo "[6/6] Applying optional patches in ./patches/..."
if [ -d "patches" ]; then
  for p in patches/*.patch; do
    [ -e "$p" ] || continue
    if git apply --3way --check "$p" >/dev/null 2>&1; then
      git apply --3way "$p"
      echo "      Applied $p"
    else
      echo "      WARN: Conflict check failed for $p"
    fi
  done
fi

if [ -x "./update-logo.sh" ] && [ -f "logo.png" ]; then
  echo "[+] Refreshing launcher icons & docs logo..."
  ./update-logo.sh
fi

echo "Done! Review with: git status && git diff --stat"