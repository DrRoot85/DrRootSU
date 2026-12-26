#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# DrRootSU Upstream Sync & Rebrand Script
# Applies branding, DrRootZygisk (ZygiskNext), DrRootSU-sui (zygisk-sui),
# and Wallhaven wallpaper endpoint after pulling from LyraVoid/FinaSU.
# ==============================================================================

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$REPO_ROOT"

# Configurable values
APP_NAME="DrRootSU"
ZYGISK_NAME="DrRootZygisk"
ZYGISK_ID="drroot_zygisk"
ZYGISK_REPO="Dr-TSNG/ZygiskNext"

SUI_NAME="DrRootSU-sui"
SUI_ID="drrootsu_sui"
SUI_REPO="https://github.com/XiaoTong6666/zygisk-sui.git"

WALLHAVEN_API="https://wallhaven.cc/api/v1/search"

echo "[1/5] Updating APK display name to '${APP_NAME}'..."
# Replace app_name in all Android strings.xml files (all locales)
find . -type f -path "*/res/values*/strings.xml" -print0 | while IFS= read -r -d '' file; do
  # Updates <string name="app_name">...</string>
  sed -i -E "s|(<string name=\"app_name\"[^>]*>)[^<]*(</string>)|\1${APP_NAME}\2|g" "$file"
  # Replace standalone visible branding occurrences of FinaSU (case-sensitive)
  sed -i -E "s|FinaSU|${APP_NAME}|g" "$file"
done

# Ensure Gradle/Manifest label matches if hardcoded
find . -type f \( -name "build.gradle" -o -name "build.gradle.kts" \) -path "*/manager/*" -print0 | \
  while IFS= read -r -d '' file; do
    sed -i -E "s|(manifestPlaceholders\[?\"appName\"\]?\s*=\s*\")[^\"]*(\")|\1${APP_NAME}\2|g" "$file"
    sed -i -E "s|(resValue\(\"string\",\s*\"app_name\",\s*\")[^\"]*(\"\))|\1${APP_NAME}\2|g" "$file"
  done

echo "[2/5] Replacing ReZygisk / FolkZygisk references with ${ZYGISK_NAME} (${ZYGISK_REPO})..."
# Swap GitHub repo strings in Kotlin/Java/JSON/Markdown/Shell configs (excluding .git and this script)
grep -rlI --exclude-dir=".git" --exclude="apply-drrootsu.sh" \
  -E "PerformanC/ReZygisk|ReZygisk|FolkZygisk|folkzygisk|rezygisk" . | while IFS= read -r file; do
    sed -i -E \
      -e "s|PerformanC/ReZygisk|${ZYGISK_REPO}|g" \
      -e "s|ReZygisk|${ZYGISK_NAME}|g" \
      -e "s|FolkZygisk|${ZYGISK_NAME}|g" \
      -e "s|rezygisk|${ZYGISK_ID}|g" \
      -e "s|folkzygisk|${ZYGISK_ID}|g" \
      "$file"
done

echo "[3/5] Replacing fina-sui references with ${SUI_NAME} (zygisk-sui)..."
grep -rlI --exclude-dir=".git" --exclude="apply-drrootsu.sh" \
  -E "fina-sui|FinaSUI|Fina-SUI" . | while IFS= read -r file; do
    sed -i -E \
      -e "s|Fina-SUI|${SUI_NAME}|g" \
      -e "s|FinaSUI|${SUI_NAME}|g" \
      -e "s|fina-sui|${SUI_ID}|g" \
      "$file"
done

# Sync zygisk-sui as a submodule if not already added
if [ -d "modules/DrRootSU-sui/.git" ] || [ -f "modules/DrRootSU-sui/.git" ]; then
  echo "      Updating existing DrRootSU-sui submodule..."
  git submodule update --remote --merge modules/DrRootSU-sui || true
else
  echo "      Adding ${SUI_REPO} as modules/DrRootSU-sui..."
  mkdir -p modules
  git submodule add "$SUI_REPO" modules/DrRootSU-sui || true
fi

# Patch module.prop inside DrRootSU-sui if present
if [ -f "modules/DrRootSU-sui/module.prop" ]; then
  sed -i -E "s|^id=.*|id=${SUI_ID}|" modules/DrRootSU-sui/module.prop
  sed -i -E "s|^name=.*|name=${SUI_NAME}|" modules/DrRootSU-sui/module.prop
fi

echo "[4/5] Generating Wallhaven wallpaper config stub..."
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

echo "[5/5] Done! Review changes with 'git status' and 'git diff --stat'."
echo "      Note: Keep your own .patch files in ./patches/ for deep Kotlin/UI edits (see README)."


if [ -d "patches" ]; then
  for p in patches/*.patch; do
    [ -e "$p" ] || continue
    git apply --3way --check "$p" && git apply --3way "$p" || echo "WARN: Check conflict in $p"
  done
fi
