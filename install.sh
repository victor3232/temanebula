#!/usr/bin/env bash
# ============================================================
# TemanNebula - one-command Nebula installer (Burgundy preset)
# Repo: https://github.com/victor3232/temanebula
# ============================================================
set -Eeuo pipefail

REPO_OWNER="victor3232"
REPO_NAME="temanebula"
REPO_REF="${TEMANEBULA_REF:-v1.0.3}"
REPO_RAW="https://raw.githubusercontent.com/${REPO_OWNER}/${REPO_NAME}/${REPO_REF}"
PANEL_DIR="${PTERODACTYL_DIR:-/var/www/pterodactyl}"
NEBULA_VERSION="1.8-3"
ASSET_VERSION="1.0.3"
BLUEPRINT_REPO_OWNER="victor3232"
BLUEPRINT_REPO_NAME="framework"
BLUEPRINT_RELEASE_TAG="beta-2026-08"
WEB_USER="www-data"

BLUE='\033[0;34m'; GREEN='\033[0;32m'; YELLOW='\033[0;33m'; RED='\033[0;31m'; NC='\033[0m'
log()  { echo -e "${BLUE}[TemanNebula]${NC} $*"; }
ok()   { echo -e "${GREEN}[OK]${NC} $*"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
die()  { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }

PRESET_ONLY=0
FORCE=0
NO_BACKUP=0
for arg in "$@"; do
  case "$arg" in
    --preset-only) PRESET_ONLY=1 ;;
    --force) FORCE=1 ;;
    --no-backup) NO_BACKUP=1 ;;
    -h|--help)
      cat <<EOF
TemanNebula installer

Usage:
  bash install.sh [options]

Options:
  --preset-only   Only apply the burgundy colors/background (no reinstall)
  --force         Reinstall Nebula if it is already installed
  --no-backup     Skip the automatic panel/database backup
  -h, --help      Show this help

Requirements:
  - root access
  - Pterodactyl panel already installed at ${PANEL_DIR}
  - Debian/Ubuntu VPS (tested on Debian 12 + Pterodactyl 1.15.2)
EOF
      exit 0
      ;;
    *) die "Unknown option: $arg (use --help)" ;;
  esac
done

[[ "${EUID}" -eq 0 ]] || die "Run as root."
[[ -f "${PANEL_DIR}/artisan" && -f "${PANEL_DIR}/.env" ]] || die "Pterodactyl panel not found at ${PANEL_DIR}. Install the panel first."

# Resolve the directory of this script when it is run from a clone.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" 2>/dev/null && pwd || true)"
if [[ -z "${SCRIPT_DIR}" || ! -f "${SCRIPT_DIR}/install.sh" ]]; then
  SCRIPT_DIR=""
fi

fetch_asset() {
  local name="$1" dest="$2"
  mkdir -p "$(dirname "$dest")"
  if [[ -n "${SCRIPT_DIR}" && -f "${SCRIPT_DIR}/${name}" ]]; then
    cp -f "${SCRIPT_DIR}/${name}" "$dest"
  else
    curl -fsSL --retry 3 "${REPO_RAW}/${name}?v=${ASSET_VERSION}" -o "$dest" || die "Could not download ${name}"
  fi
}

install_packages() {
  log "Installing/checking system dependencies..."
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -y >/dev/null 2>&1 || warn "apt-get update failed; continuing."
  apt-get install -y curl wget git unzip zip jq ca-certificates gnupg lsb-release >/dev/null 2>&1 \
    || die "Failed to install base packages."
  apt-get install -y mariadb-client >/dev/null 2>&1 \
    || apt-get install -y default-mysql-client >/dev/null 2>&1 \
    || warn "No mysql client package found; DB backup may fail."
  ok "System dependencies ready."
}

ensure_node() {
  local major=0
  if command -v node >/dev/null 2>&1; then
    major="$(node -v | sed 's/^v//; s/\..*//')"
  fi
  if [[ "${major}" -lt 22 ]]; then
    log "Installing Node.js 22..."
    curl -fsSL https://deb.nodesource.com/setup_22.x | bash - >/dev/null 2>&1 \
      || die "Failed to add NodeSource repository."
    apt-get install -y nodejs >/dev/null 2>&1 || die "Failed to install Node.js."
  fi
  command -v yarn >/dev/null 2>&1 || npm i -g yarn >/dev/null 2>&1 || die "Failed to install Yarn."
  ok "Node $(node -v) / Yarn $(yarn -v)"
}

ensure_swap() {
  local avail
  avail="$(awk '/MemAvailable/ {print int($2/1024)}' /proc/meminfo)"
  if [[ "${avail}" -lt 1500 ]] && ! swapon --show 2>/dev/null | grep -q .; then
    log "Low memory detected; creating a temporary 4G swap file for the asset build..."
    fallocate -l 4G /swapfile-temanebula 2>/dev/null || dd if=/dev/zero of=/swapfile-temanebula bs=1M count=4096 status=none
    chmod 600 /swapfile-temanebula
    mkswap /swapfile-temanebula >/dev/null 2>&1
    swapon /swapfile-temanebula || warn "Could not enable swap."
    ok "Temporary swap enabled."
  fi
}

ensure_node_modules() {
  cd "${PANEL_DIR}"
  if [[ ! -d node_modules ]] || ! compgen -G "node_modules/*webpack*" >/dev/null 2>&1; then
    log "Installing panel Node modules (this can take a few minutes)..."
    NODE_OPTIONS="--max-old-space-size=3072" yarn install --frozen-lockfile --network-timeout 600000 >/dev/null 2>&1 \
      || NODE_OPTIONS="--max-old-space-size=3072" yarn install --network-timeout 600000 >/dev/null 2>&1 \
      || die "yarn install failed."
    ok "Node modules installed."
  fi
}

backup_panel() {
  [[ "${NO_BACKUP}" -eq 1 ]] && { warn "Backup skipped (--no-backup)."; return; }
  log "Creating a panel + database backup..."
  BACKUP_DIR="/root/temanebula-backup-$(date +%Y%m%d-%H%M%S)"
  mkdir -p "${BACKUP_DIR}"

  tar -czpf "${BACKUP_DIR}/panel.tar.gz" -C /var/www --exclude='pterodactyl/node_modules' pterodactyl \
    || die "Panel backup failed."

  cat > /tmp/temanebula-db.php <<'PHP'
<?php
require '/var/www/pterodactyl/vendor/autoload.php';
$app = require '/var/www/pterodactyl/bootstrap/app.php';
$app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();
$c = config('database.connections.mysql');
file_put_contents('/tmp/temanebula-my.cnf', "[client]\nuser={$c['username']}\npassword={$c['password']}\nhost={$c['host']}\nport={$c['port']}\n");
file_put_contents('/tmp/temanebula-dbname', $c['database']);
PHP
  php /tmp/temanebula-db.php >/dev/null 2>&1 || die "Could not read database config."
  cp /tmp/temanebula-my.cnf "${BACKUP_DIR}/my.cnf"
  chmod 600 "${BACKUP_DIR}/my.cnf"
  cp /tmp/temanebula-dbname "${BACKUP_DIR}/dbname"
  local dbname
  dbname="$(cat "${BACKUP_DIR}/dbname")"

  if command -v mysqldump >/dev/null 2>&1; then
    mysqldump --defaults-extra-file="${BACKUP_DIR}/my.cnf" --single-transaction --quick --skip-lock-tables "${dbname}" \
      | gzip -1 > "${BACKUP_DIR}/database.sql.gz" || die "Database backup failed."
  else
    warn "mysqldump not available; database backup skipped."
  fi

  cp /etc/nginx/sites-available/pterodactyl.conf "${BACKUP_DIR}/pterodactyl.conf" 2>/dev/null || true

  cat > "${BACKUP_DIR}/restore.sh" <<EOF
#!/usr/bin/env bash
set -e
BK="\${BK:-${BACKUP_DIR}}"
DBNAME="\$(cat "\${BK}/dbname")"
cd /var/www
php /var/www/pterodactyl/artisan down 2>/dev/null || true
rm -rf /var/www/pterodactyl
tar -xzf "\${BK}/panel.tar.gz" -C /var/www
if [ -f "\${BK}/database.sql.gz" ]; then
  mysql --defaults-extra-file="\${BK}/my.cnf" "\${DBNAME}" < <(gzip -dc "\${BK}/database.sql.gz")
  mysql --defaults-extra-file="\${BK}/my.cnf" "\${DBNAME}" -e "DROP TABLE IF EXISTS extension_cached_metadata; DELETE FROM settings WHERE \`key\` LIKE 'nebula%' OR \`key\` LIKE 'blueprint%';" 2>/dev/null || true
fi
chown -R ${WEB_USER}:${WEB_USER} /var/www/pterodactyl
cd /var/www/pterodactyl
php artisan optimize:clear 2>/dev/null || true
php artisan up 2>/dev/null || true
echo "Restore complete: \${BK}"
EOF
  chmod +x "${BACKUP_DIR}/restore.sh"
  sha256sum "${BACKUP_DIR}/panel.tar.gz" "${BACKUP_DIR}/database.sql.gz" 2>/dev/null > "${BACKUP_DIR}/SHA256SUMS" || true
  ok "Backup saved: ${BACKUP_DIR}"
}

install_blueprint() {
  cd "${PANEL_DIR}"
  if [[ -f .blueprint/extensions/blueprint/private/db/is_installed ]]; then
    ok "Blueprint already installed; skipping."
    return
  fi

  log "Installing Blueprint Framework (pinned ${BLUEPRINT_RELEASE_TAG})..."
  ensure_node_modules

  local url
  url="https://github.com/${BLUEPRINT_REPO_OWNER}/${BLUEPRINT_REPO_NAME}/releases/download/${BLUEPRINT_RELEASE_TAG}/release.zip"

  log "Downloading Blueprint from ${BLUEPRINT_REPO_OWNER}/${BLUEPRINT_REPO_NAME}..."
  if ! curl -fsSL "${url}" -o release.zip; then
    warn "Fork release is not available; falling back to pinned upstream ${BLUEPRINT_RELEASE_TAG}."
    curl -fsSL "https://github.com/BlueprintFramework/framework/releases/download/${BLUEPRINT_RELEASE_TAG}/release.zip" -o release.zip \
      || die "Could not download the pinned Blueprint release."
  fi
  unzip -oq release.zip || die "Could not unzip Blueprint."

  sed -i 's|export NODE_OPTIONS="--openssl-legacy-provider"|export NODE_OPTIONS="--openssl-legacy-provider --max-old-space-size=3072"|' blueprint.sh 2>/dev/null || true

  log "Running Blueprint installer (asset build can take a few minutes)..."
  if ! printf 'y\n' | TERM=xterm nice -n 10 ionice -c2 -n7 bash blueprint.sh >/tmp/temanebula-blueprint.log 2>&1; then
    php artisan up >/dev/null 2>&1 || true
    tail -40 /tmp/temanebula-blueprint.log || true
    die "Blueprint installation failed."
  fi
  rm -f release.zip
  ok "Blueprint installed."
}

nebulabp() {
  if command -v blueprint >/dev/null 2>&1; then
    blueprint "$@"
  else
    # The shortcut passes -bash first; replicate that when the shortcut is missing.
    bash "${PANEL_DIR}/blueprint.sh" -bash "$@"
  fi
}

install_nebula() {
  cd "${PANEL_DIR}"
  if grep -q '|nebula,' .blueprint/extensions/blueprint/private/db/installed_extensions 2>/dev/null; then
    if [[ "${FORCE}" -eq 1 ]]; then
      log "Reinstalling Nebula (--force)..."
      printf 'y\n' | TERM=xterm nebulabp -remove nebula >/tmp/temanebula-remove.log 2>&1 || true
    else
      ok "Nebula already installed; skipping theme install."
      return
    fi
  fi

  log "Installing Nebula theme..."
  fetch_asset "nebulaptero.zip" "/var/www/nebulaptero.zip"
  unzip -oq /var/www/nebulaptero.zip -d /var/www/ || die "Could not extract Nebula zip."
  [[ -f "${PANEL_DIR}/nebula.blueprint" ]] || die "nebula.blueprint not found after extraction."

  if ! printf '\n\n' | TERM=xterm nice -n 10 ionice -c2 -n7 nebulabp -install nebula >/tmp/temanebula-nebula.log 2>&1; then
    php artisan up >/dev/null 2>&1 || true
    tail -60 /tmp/temanebula-nebula.log || true
    die "Nebula installation failed."
  fi
  rm -f /var/www/nebulaptero.zip "${PANEL_DIR}/nebula.blueprint"
  ok "Nebula installed."
}

apply_preset() {
  log "Applying the burgundy preset..."
  fetch_asset "assets/nebula-burgundy-bg.webp" "${PANEL_DIR}/public/nebula-burgundy-bg.webp"
  fetch_asset "assets/burgundy.css" "${PANEL_DIR}/public/nebula-burgundy.css"
  fetch_asset "scripts/apply-preset.php" "/tmp/temanebula-apply-preset.php"

  php /tmp/temanebula-apply-preset.php "${NEBULA_VERSION}" || die "Could not apply the preset."

  # Load the extra CSS after the Nebula theme styles.
  local f
  for f in \
    "${PANEL_DIR}/.blueprint/extensions/nebula/views/wrapper/theme/panel.blade.php" \
    "${PANEL_DIR}/.blueprint/extensions/nebula/views/wrapper/theme/auth.blade.php"; do
    [[ -f "$f" ]] || continue
    if ! grep -q 'TEMANEBULA_BURGUNDY_CSS' "$f"; then
      printf '\n<link rel="stylesheet" href="/nebula-burgundy.css?v=burgundy-1"> <!-- TEMANEBULA_BURGUNDY_CSS -->\n' >> "$f"
    fi
  done

  chown "${WEB_USER}:${WEB_USER}" "${PANEL_DIR}/public/nebula-burgundy-bg.webp" "${PANEL_DIR}/public/nebula-burgundy.css" 2>/dev/null || true
  chown "${WEB_USER}:${WEB_USER}" "${PANEL_DIR}/.blueprint/extensions/nebula/views/wrapper/theme/panel.blade.php" "${PANEL_DIR}/.blueprint/extensions/nebula/views/wrapper/theme/auth.blade.php" 2>/dev/null || true
  ok "Burgundy preset applied."
}


apply_search_patch() {
  local target="${PANEL_DIR}/resources/scripts/components/dashboard/DashboardContainer.tsx"
  if [[ ! -f "${target}" ]]; then
    warn "Dashboard container not found; skipping server search."
    return 0
  fi
  if grep -q 'TEMANEBULA_SEARCH_PATCH' "${target}"; then
    ok "Server search is already installed."
    return 0
  fi
  if ! grep -q 'show_all_servers' "${target}"; then
    warn "Panel source is not compatible with this search patch; skipping."
    return 0
  fi

  log "Adding the server search box to the dashboard..."
  local patch="/tmp/temanebula-DashboardContainer.tsx"
  fetch_asset "patches/DashboardContainer.tsx" "${patch}"

  local ts srcbak assetbak
  ts="$(date +%Y%m%d-%H%M%S)"
  srcbak="/root/DashboardContainer.tsx.bak-${ts}"
  assetbak="/root/assets-backup-temanebula-${ts}"
  cp -a "${target}" "${srcbak}" 2>/dev/null || true
  cp -a "${PANEL_DIR}/public/assets" "${assetbak}" 2>/dev/null || true
  cp -f "${patch}" "${target}"
  chown "${WEB_USER}:${WEB_USER}" "${target}" 2>/dev/null || true

  ensure_node_modules
  cd "${PANEL_DIR}"
  log "Rebuilding panel assets for the search box (this can take a few minutes)..."
  if ! env NODE_OPTIONS="--openssl-legacy-provider --max-old-space-size=3072" \
      nice -n 10 ionice -c2 -n7 yarn build:production >/tmp/temanebula-search-build.log 2>&1; then
    warn "Search build failed; restoring the previous panel assets."
    rm -rf "${PANEL_DIR}/public/assets"
    cp -a "${assetbak}" "${PANEL_DIR}/public/assets" 2>/dev/null || true
    cp -a "${srcbak}" "${target}" 2>/dev/null || true
    tail -30 /tmp/temanebula-search-build.log 2>/dev/null || true
    return 0
  fi
  ok "Server search added to the dashboard."
}

clear_caches() {
  cd "${PANEL_DIR}"
  php artisan view:clear >/dev/null 2>&1 || true
  php artisan route:clear >/dev/null 2>&1 || true
  php artisan cache:clear >/dev/null 2>&1 || true
  php artisan bp:cache >/dev/null 2>&1 || true
  php artisan up >/dev/null 2>&1 || true
}

summary() {
  local url
  url="$(php -r 'require "/var/www/pterodactyl/vendor/autoload.php"; $app=require "/var/www/pterodactyl/bootstrap/app.php"; $app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap(); echo rtrim(config("app.url"), "/");' 2>/dev/null || echo "https://your-panel")"
  echo
  echo -e "${GREEN}=========================================================${NC}"
  echo -e "${GREEN}  TemanNebula installed successfully${NC}"
  echo -e "${GREEN}=========================================================${NC}"
  echo " Panel      : ${url}"
  echo " Theme      : Nebula ${NEBULA_VERSION} + Burgundy preset"
  echo " Login      : themed burgundy"
  echo " Dashboard  : themed burgundy"
  echo " Background : ${url}/nebula-burgundy-bg.webp"
  echo
  echo " Next steps:"
  echo "  1. Open ${url} and hard refresh (Ctrl+Shift+R)."
  echo "  2. Check the login page and the dashboard."
  echo "  3. Optional: Admin -> Extensions -> Nebula -> Designer."
  echo
  if [[ -n "${BACKUP_DIR:-}" && -f "${BACKUP_DIR}/restore.sh" ]]; then
    echo " Backup     : ${BACKUP_DIR}"
    echo " Rollback   : bash ${BACKUP_DIR}/restore.sh"
  fi
  echo
  echo " Re-apply only the colors later:"
  echo "  bash <(curl -fsSL "${REPO_RAW}/install.sh?v=${ASSET_VERSION}") --preset-only"
  echo -e "${GREEN}=========================================================${NC}"
}

main() {
  log "Starting TemanNebula..."
  install_packages
  ensure_node
  ensure_swap

  if [[ "${PRESET_ONLY}" -eq 0 ]]; then
    backup_panel
    install_blueprint
    install_nebula
    apply_search_patch
  else
    log "Preset-only mode: skipping Blueprint/Nebula installation."
  fi

  apply_preset
  clear_caches
  summary
}

main
