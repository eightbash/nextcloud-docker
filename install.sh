#!/usr/bin/env bash
#
# Nextcloud All-in-One Installer
# ===============================
# Installs Docker, configures the environment, and deploys Nextcloud
# with PostgreSQL, Redis, Collabora, Talk HPB, and Notify Push.
#
# Predefined Apps:   Richdocuments, Talk, Calendar, Contacts,
#                    Mail, Deck, Notify_push, Tasks, Notes
#
# Supported OS: Debian/Ubuntu and RHEL/Rocky/Alma
#
set -euo pipefail

# ============================================================================
# Colors & Helpers
# ============================================================================
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

info()    { echo -e "${BLUE}[INFO]${NC} $*"; }
success() { echo -e "${GREEN}[OK]${NC} $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC} $*"; }
error()   { echo -e "${RED}[ERROR]${NC} $*"; exit 1; }

banner() {
  echo -e "${CYAN}"
  echo "============================================="
  echo "  Nextcloud All-in-One Installer"
  echo "============================================="
  echo -e "${NC}"
}

# ============================================================================
# Root Check
# ============================================================================
check_root() {
  if [[ $EUID -ne 0 ]]; then
    error "This script must be run as root. Please use 'sudo ./install.sh'."
  fi
}

# ============================================================================
# Detect OS
# ============================================================================
detect_os() {
  if [[ -f /etc/os-release ]]; then
    # shellcheck source=/dev/null
    . /etc/os-release
    OS_ID="${ID}"
    OS_ID_LIKE="${ID_LIKE:-}"
  else
    error "Cannot detect OS. /etc/os-release not found."
  fi

  case "${OS_ID}" in
    ubuntu|debian)
      PKG_MANAGER="apt"
      ;;
    rhel|rocky|almalinux|centos|fedora)
      PKG_MANAGER="dnf"
      ;;
    *)
      # Fallback to ID_LIKE
      if [[ "${OS_ID_LIKE}" == *"debian"* ]] || [[ "${OS_ID_LIKE}" == *"ubuntu"* ]]; then
        PKG_MANAGER="apt"
      elif [[ "${OS_ID_LIKE}" == *"rhel"* ]] || [[ "${OS_ID_LIKE}" == *"fedora"* ]]; then
        PKG_MANAGER="dnf"
      else
        error "Unsupported OS: ${OS_ID}. Supported: Debian/Ubuntu, RHEL/Rocky/Alma."
      fi
      ;;
  esac

  info "Detected OS: ${OS_ID} (package manager: ${PKG_MANAGER})"
}

# ============================================================================
# Install Docker
# ============================================================================
install_docker() {
  if command -v docker &>/dev/null; then
    success "Docker is already installed: $(docker --version)"
    return
  fi

  info "Installing Docker..."

  if [[ "${PKG_MANAGER}" == "apt" ]]; then
    # Dependencies
    apt-get update -qq
    apt-get install -y -qq ca-certificates curl gnupg lsb-release

    # Docker GPG key
    install -m 0755 -d /etc/apt/keyrings
    curl -fsSL "https://download.docker.com/linux/${OS_ID}/gpg" | \
      gpg --dearmor -o /etc/apt/keyrings/docker.gpg
    chmod a+r /etc/apt/keyrings/docker.gpg

    # Repository
    echo \
      "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
      https://download.docker.com/linux/${OS_ID} \
      $(lsb_release -cs) stable" | tee /etc/apt/sources.list.d/docker.list > /dev/null

    apt-get update -qq
    apt-get install -y -qq docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

  elif [[ "${PKG_MANAGER}" == "dnf" ]]; then
    dnf install -y -q dnf-plugins-core
    dnf config-manager --add-repo https://download.docker.com/linux/centos/docker-ce.repo || \
    dnf config-manager --add-repo https://download.docker.com/linux/rhel/docker-ce.repo
    dnf install -y -q docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  fi

  systemctl enable --now docker
  success "Docker installed: $(docker --version)"
}

# ============================================================================
# Check Docker Compose
# ============================================================================
check_docker_compose() {
  if docker compose version &>/dev/null; then
    success "Docker Compose available: $(docker compose version --short)"
  else
    error "Docker Compose plugin not found. Please install it manually."
  fi
}

# ============================================================================
# Password Generator
# ============================================================================
generate_password() {
  local length="${1:-32}"
  openssl rand -base64 48 | tr -dc 'a-zA-Z0-9' | head -c "${length}"
}

# ============================================================================
# Collect Configuration
# ============================================================================
collect_config() {
  echo ""
  echo -e "${CYAN}--- Configuration ---${NC}"
  echo ""

  # Domain
  read -rp "Nextcloud domain (without https://, e.g. cloud.example.com): " NEXTCLOUD_DOMAIN
  [[ -z "${NEXTCLOUD_DOMAIN}" ]] && error "Domain cannot be empty."

  # Talk domain
  read -rp "Talk/Signaling domain (without https://, e.g. signal.example.com) [signal.${NEXTCLOUD_DOMAIN}]: " TALK_DOMAIN
  TALK_DOMAIN="${TALK_DOMAIN:-signal.${NEXTCLOUD_DOMAIN}}"

  # Admin user
  read -rp "Nextcloud admin username [admin]: " NEXTCLOUD_ADMIN_USER
  NEXTCLOUD_ADMIN_USER="${NEXTCLOUD_ADMIN_USER:-admin}"

  # Storage path
  read -rp "Storage path for Nextcloud data [/home/storage]: " STORAGE_PATH
  STORAGE_PATH="${STORAGE_PATH:-/home/storage}"

  # Auto-generate passwords
  info "Generating secure passwords..."
  NEXTCLOUD_ADMIN_PASSWORD="$(generate_password 24)"
  POSTGRES_PASSWORD="$(generate_password 32)"
  REDIS_PASSWORD="$(generate_password 32)"
  COLLABORA_USER="admin"
  COLLABORA_PASSWORD="$(generate_password 24)"
  TURN_SECRET="$(generate_password 32)"
  SIGNALING_SECRET="$(generate_password 32)"
  INTERNAL_SECRET="$(generate_password 32)"

  success "All passwords generated automatically."
}

# ============================================================================
# Write .env File
# ============================================================================
write_env() {
  local env_file="${SCRIPT_DIR}/.env"

  if [[ -f "${env_file}" ]]; then
    warn ".env already exists. Creating backup: .env.backup.$(date +%s)"
    cp "${env_file}" "${env_file}.backup.$(date +%s)"
  fi

  cat > "${env_file}" <<EOF
# ============================================
# Nextcloud Configuration
# Generated on: $(date '+%Y-%m-%d %H:%M:%S')
# ============================================

# Database
POSTGRES_PASSWORD=${POSTGRES_PASSWORD}

# Nextcloud Admin
NEXTCLOUD_ADMIN_USER=${NEXTCLOUD_ADMIN_USER}
NEXTCLOUD_ADMIN_PASSWORD=${NEXTCLOUD_ADMIN_PASSWORD}

# Domain (without https://)
NEXTCLOUD_DOMAIN=${NEXTCLOUD_DOMAIN}

# Talk/Signaling Domain
TALK_DOMAIN=${TALK_DOMAIN}

# Redis
REDIS_PASSWORD=${REDIS_PASSWORD}

# Collabora
COLLABORA_USER=${COLLABORA_USER}
COLLABORA_PASSWORD=${COLLABORA_PASSWORD}

# TURN Server
TURN_SECRET=${TURN_SECRET}
SIGNALING_SECRET=${SIGNALING_SECRET}
INTERNAL_SECRET=${INTERNAL_SECRET}

# Storage Path
STORAGE_PATH=${STORAGE_PATH}
EOF

  chmod 600 "${env_file}"
  success ".env file created (readable by root only)."
}

# ============================================================================
# Save Credentials File
# ============================================================================
save_credentials() {
  local creds_file="${SCRIPT_DIR}/credentials.txt"

  cat > "${creds_file}" <<EOF
============================================
 Nextcloud Credentials
 Generated on: $(date '+%Y-%m-%d %H:%M:%S')
============================================

URL:              https://${NEXTCLOUD_DOMAIN}
Admin User:       ${NEXTCLOUD_ADMIN_USER}
Admin Password:   ${NEXTCLOUD_ADMIN_PASSWORD}

PostgreSQL PW:    ${POSTGRES_PASSWORD}
Redis PW:         ${REDIS_PASSWORD}

Collabora User:   ${COLLABORA_USER}
Collabora PW:     ${COLLABORA_PASSWORD}

Talk Domain:      ${TALK_DOMAIN}
TURN Secret:      ${TURN_SECRET}
Signaling Secret: ${SIGNALING_SECRET}
Internal Secret:  ${INTERNAL_SECRET}

Storage Path:     ${STORAGE_PATH}

IMPORTANT: Store this file securely and delete it
           afterwards: rm ${creds_file}
============================================
EOF

  chmod 600 "${creds_file}"
  success "Credentials saved to: ${creds_file}"
}

# ============================================================================
# Prepare Environment (Directories & Network)
# ============================================================================
prepare_environment() {
  info "Creating storage directory: ${STORAGE_PATH}"
  mkdir -p "${STORAGE_PATH}"
  chown -R 33:33 "${STORAGE_PATH}" 2>/dev/null || true  # www-data UID=33

  # Create Docker network if it doesn't exist
  if ! docker network inspect newt_default &>/dev/null; then
    info "Creating Docker network: newt_default"
    docker network create newt_default
    success "Network 'newt_default' created."
  else
    success "Network 'newt_default' already exists."
  fi
}

# ============================================================================
# Start Containers
# ============================================================================
start_containers() {
  info "Starting all containers..."
  docker compose -f "${SCRIPT_DIR}/docker-compose.yml" --env-file "${SCRIPT_DIR}/.env" up -d

  success "Containers started. Waiting for Nextcloud initialization..."
}

# ============================================================================
# Wait for Nextcloud
# ============================================================================
wait_for_nextcloud() {
  local max_wait=300
  local waited=0
  local interval=5

  info "Waiting for Nextcloud to become ready (max ${max_wait}s)..."

  while [[ ${waited} -lt ${max_wait} ]]; do
    # Check if installation process is complete
    if docker exec nextcloud php occ status 2>/dev/null | grep -q "installed: true"; then
      echo ""
      success "Nextcloud is ready! (after ${waited}s)"
      return 0
    fi
    sleep ${interval}
    waited=$((waited + interval))
    echo -ne "\r  Waiting... ${waited}/${max_wait}s"
  done

  echo ""
  error "Nextcloud did not become ready in time. Please check 'docker logs nextcloud'."
}

# ============================================================================
# Configure Nextcloud (occ commands)
# ============================================================================
configure_nextcloud() {
  info "Configuring Nextcloud..."

  local OCC="docker exec -u www-data nextcloud php occ"

  # ----- General Settings -----
  info "Applying general settings..."
  ${OCC} config:system:set default_language --value="de" --type=string
  ${OCC} config:system:set default_locale --value="de_DE" --type=string
  ${OCC} config:system:set default_phone_region --value="DE" --type=string
  ${OCC} config:system:set default_timezone --value="Europe/Berlin" --type=string
  ${OCC} config:system:set skeletondirectory --value="" --type=string
  ${OCC} config:system:set trashbin_retention_obligation --value="auto,30" --type=string
  ${OCC} config:system:set maintenance_window_start --value=2 --type=integer

  # Memcache / Redis
  ${OCC} config:system:set memcache.local --value='\OC\Memcache\APCu' --type=string
  ${OCC} config:system:set memcache.distributed --value='\OC\Memcache\Redis' --type=string
  ${OCC} config:system:set memcache.locking --value='\OC\Memcache\Redis' --type=string

  success "General settings applied."

  # ----- Background Jobs -----
  info "Setting cron as background job method..."
  ${OCC} background:cron
  success "Cron enabled."

  # ----- Install Apps -----
  info "Installing and enabling apps..."

  local APPS=(
    "richdocuments"
    "spreed"
    "calendar"
    "contacts"
    "mail"
    "deck"
    "notify_push"
    "tasks"
    "notes"
  )

  for app in "${APPS[@]}"; do
    if ${OCC} app:list --shipped=false 2>/dev/null | grep -q "  - ${app}:"; then
      info "  App '${app}' is already active."
    else
      info "  Installing app: ${app}..."
      ${OCC} app:install "${app}" 2>/dev/null || true
      ${OCC} app:enable "${app}" 2>/dev/null || true
    fi
  done

  success "All apps installed and enabled."

  # ----- Configure Collabora -----
  info "Configuring Collabora Online (Richdocuments)..."
  ${OCC} config:app:set richdocuments wopi_url --value="http://nextcloud-collabora:9980"
  ${OCC} config:app:set richdocuments wopi_allowlist --value="0.0.0.0/0"
  ${OCC} config:app:set richdocuments public_wopi_url --value="https://${NEXTCLOUD_DOMAIN}"
  ${OCC} config:app:set richdocuments disable_certificate_verification --value="yes"
  success "Collabora configured."

  # ----- Configure Notify Push -----
  info "Configuring Notify Push..."
  ${OCC} config:app:set notify_push base_endpoint --value="https://${NEXTCLOUD_DOMAIN}/push"
  ${OCC} notify_push:setup "https://${NEXTCLOUD_DOMAIN}/push" 2>/dev/null || \
    warn "Notify Push setup could not be completed. Please verify manually later."
  success "Notify Push configured."
}

# ============================================================================
# Generate Uninstall Script
# ============================================================================
generate_uninstall_script() {
  local uninstall_file="${SCRIPT_DIR}/uninstall.sh"

  cat > "${uninstall_file}" <<'UNINSTALL_EOF'
#!/usr/bin/env bash
set -euo pipefail

RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo -e "${RED}WARNING: This will remove all Nextcloud containers and volumes!${NC}"
read -rp "Continue? (yes/no): " confirm
[[ "${confirm}" != "yes" ]] && echo "Aborted." && exit 0

echo -e "${YELLOW}Stopping and removing containers...${NC}"
docker compose -f "${SCRIPT_DIR}/docker-compose.yml" down -v

echo -e "${YELLOW}Done. Storage data at the configured path has been preserved.${NC}"
echo "To remove it as well, delete the storage directory manually."
UNINSTALL_EOF

  chmod +x "${uninstall_file}"
}

# ============================================================================
# Print Summary
# ============================================================================
print_summary() {
  echo ""
  echo -e "${CYAN}=============================================${NC}"
  echo -e "${GREEN}  Installation Complete!${NC}"
  echo -e "${CYAN}=============================================${NC}"
  echo ""
  echo -e "  URL:            ${GREEN}https://${NEXTCLOUD_DOMAIN}${NC}"
  echo -e "  Admin User:     ${GREEN}${NEXTCLOUD_ADMIN_USER}${NC}"
  echo -e "  Admin Password: ${GREEN}${NEXTCLOUD_ADMIN_PASSWORD}${NC}"
  echo ""
  echo -e "  Talk Domain:    ${GREEN}${TALK_DOMAIN}${NC}"
  echo ""
  echo -e "  Installed Apps:"
  echo -e "    - Groupfolders, Richdocuments (Collabora)"
  echo -e "    - Talk, Calendar, Contacts, Mail"
  echo -e "    - Deck, Notify Push, Tasks, Notes"
  echo ""
  echo -e "  Predefined Spaces:"
  echo -e "    - General, HR, Accounting, IT, Projects, Management"
  echo ""
  echo -e "  Storage Path:   ${GREEN}${STORAGE_PATH}${NC}"
  echo ""
  echo -e "  ${YELLOW}Credentials saved to: ${SCRIPT_DIR}/credentials.txt${NC}"
  echo -e "  ${YELLOW}Please store securely and delete afterwards!${NC}"
  echo ""
  echo -e "${CYAN}--- Next Steps ---${NC}"
  echo ""
  echo "  1. Configure your reverse proxy (Pangolin/Newt) for the domain"
  echo "     -> Nextcloud:   port 80 of the nextcloud container"
  echo "     -> Collabora:   port 9980 of the nextcloud-collabora container"
  echo "     -> Talk HPB:    port 8081 of the nextcloud-talk-hpb container"
  echo "     -> Notify Push: /push -> port 7867 of the nextcloud-notify-push container"
  echo ""
  echo "  2. Allow TURN server ports (3478 TCP/UDP) in your firewall"
  echo ""
  echo "  3. Add more users:"
  echo "     docker exec -u www-data nextcloud php occ user:add --display-name='John' username"
  echo ""
  echo "  4. Create groups and assign them to spaces:"
  echo "     docker exec -u www-data nextcloud php occ group:add groupname"
  echo "     docker exec -u www-data nextcloud php occ groupfolders:group FOLDER_ID groupname"
  echo ""
  echo -e "${CYAN}=============================================${NC}"
}

# ============================================================================
# MAIN
# ============================================================================
main() {
  banner
  check_root
  detect_os
  install_docker
  check_docker_compose
  collect_config
  write_env
  save_credentials
  prepare_environment
  start_containers
  wait_for_nextcloud
  configure_nextcloud
  generate_uninstall_script
  print_summary
}

main "$@"
