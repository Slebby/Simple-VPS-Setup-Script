#!/usr/bin/env bash
set -Eeuo pipefail

# ==========================================
# Server Initial Setup
# Supported: Debian / Ubuntu
# ==========================================

if [[ "$EUID" -ne 0 ]]; then
    echo "ERROR: Please run this script as root or using sudo."
    exit 1
fi

if [[ $# -ne 2 ]]; then
    echo "Usage: sudo bash $0 <username> <public-key-file>"
    echo "Example: sudo bash $0 admin /root/id_ed25519.pub"
    exit 1
fi

USERNAME="$1"
PUBLIC_KEY_FILE="$2"

# Validate username
if [[ ! "$USERNAME" =~ ^[a-z_][a-z0-9_-]*[$]?$ ]]; then
    echo "ERROR: Invalid username."
    exit 1
fi

# Validate public key file
if [[ ! -f "$PUBLIC_KEY_FILE" ]]; then
    echo "ERROR: SSH public key file not found."
    exit 1
fi

if ! ssh-keygen -lf "$PUBLIC_KEY_FILE" >/dev/null 2>&1; then
    echo "ERROR: Invalid SSH public key."
    exit 1
fi

# Detect operating system
if [[ ! -f /etc/os-release ]]; then
    echo "ERROR: Cannot identify operating system."
    exit 1
fi

source /etc/os-release

case "$ID" in
    debian|ubuntu)
        ;;
    *)
        echo "ERROR: Only Debian and Ubuntu are supported."
        exit 1
        ;;
esac

echo "=========================================="
echo " Starting server setup"
echo "=========================================="
echo "OS: $PRETTY_NAME"
echo "User: $USERNAME"
echo

# ==========================================
# 1. Update system and install dependencies
# ==========================================

echo "[1/8] Updating system and installing dependencies..."

apt-get update

apt-get install -y \
    ca-certificates \
    curl \
    sudo \
    openssh-server

# ==========================================
# 2. Create user and set password
# ==========================================

echo "[2/8] Creating user..."

if id "$USERNAME" >/dev/null 2>&1; then
    echo "User already exists."
else
    useradd -m -s /bin/bash "$USERNAME"
fi

# Assign sudo privileges
usermod -aG sudo "$USERNAME"

# Set user password for sudo authentication
echo
echo "Please set a password for user: $USERNAME"
passwd "$USERNAME"

# ==========================================
# 3. Configure SSH public key
# ==========================================

echo "[3/8] Configuring SSH public key..."

USER_HOME="$(getent passwd "$USERNAME" | cut -d: -f6)"

if [[ -z "$USER_HOME" || ! -d "$USER_HOME" ]]; then
    echo "ERROR: User home directory not found."
    exit 1
fi

SSH_DIR="$USER_HOME/.ssh"
AUTHORIZED_KEYS="$SSH_DIR/authorized_keys"

install -d -m 700 -o "$USERNAME" -g "$USERNAME" "$SSH_DIR"

touch "$AUTHORIZED_KEYS"

chown "$USERNAME:$USERNAME" "$AUTHORIZED_KEYS"
chmod 600 "$AUTHORIZED_KEYS"

# Add SSH key if it does not already exist
while IFS= read -r KEY || [[ -n "$KEY" ]]; do
    [[ -z "$KEY" || "$KEY" == \#* ]] && continue

    if ! grep -qxF "$KEY" "$AUTHORIZED_KEYS"; then
        echo "$KEY" >> "$AUTHORIZED_KEYS"
    fi
done < "$PUBLIC_KEY_FILE"

chown "$USERNAME:$USERNAME" "$AUTHORIZED_KEYS"
chmod 600 "$AUTHORIZED_KEYS"

# ==========================================
# 4. Install Docker
# ==========================================

echo "[4/8] Installing Docker..."

install -m 0755 -d /etc/apt/keyrings

curl -fsSL "https://download.docker.com/linux/$ID/gpg" \
    -o /etc/apt/keyrings/docker.asc

chmod a+r /etc/apt/keyrings/docker.asc

ARCH="$(dpkg --print-architecture)"
CODENAME="${VERSION_CODENAME:-}"

if [[ -z "$CODENAME" ]]; then
    echo "ERROR: Cannot determine OS version codename."
    exit 1
fi

echo \
  "deb [arch=$ARCH signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/$ID $CODENAME stable" \
  > /etc/apt/sources.list.d/docker.list

apt-get update

apt-get install -y \
    docker-ce \
    docker-ce-cli \
    containerd.io \
    docker-buildx-plugin \
    docker-compose-plugin

# Enable Docker
systemctl enable --now docker

# ==========================================
# 5. Assign Docker group
# ==========================================

echo "[5/8] Assigning Docker permissions..."

usermod -aG docker "$USERNAME"

# ==========================================
# 6. Configure SSH security
# ==========================================

echo "[6/8] Hardening SSH configuration..."

SSHD_DIR="/etc/ssh/sshd_config.d"
SSHD_HARDENING="$SSHD_DIR/00-server-hardening.conf"

install -d -m 0755 "$SSHD_DIR"

# Back up existing configuration
if [[ -f "$SSHD_HARDENING" ]]; then
    cp -a "$SSHD_HARDENING" \
        "${SSHD_HARDENING}.backup.$(date +%Y%m%d%H%M%S)"
fi

cat > "$SSHD_HARDENING" <<'EOF'
# Server SSH hardening

PermitRootLogin no

PubkeyAuthentication yes
AuthenticationMethods publickey

PasswordAuthentication no
KbdInteractiveAuthentication no

PermitEmptyPasswords no
EOF

chmod 644 "$SSHD_HARDENING"

# ==========================================
# 7. Validate SSH configuration
# ==========================================

echo "[7/8] Validating SSH configuration..."

if ! sshd -t; then
    echo "ERROR: SSH configuration is invalid!"
    echo "Removing the newly created hardening configuration."
    rm -f "$SSHD_HARDENING"
    exit 1
fi

EFFECTIVE_CONFIG="$(sshd -T)"

for SETTING in \
    "permitrootlogin no" \
    "pubkeyauthentication yes" \
    "passwordauthentication no" \
    "kbdinteractiveauthentication no" \
    "authenticationmethods publickey"
do
    if ! grep -qx "$SETTING" <<< "$EFFECTIVE_CONFIG"; then
        echo "ERROR: SSH setting not effective: $SETTING"
        echo "SSH service will NOT be reloaded."
        exit 1
    fi
done

# ==========================================
# 8. Reload SSH service
# ==========================================

echo "[8/8] Reloading SSH service..."

if systemctl is-active --quiet ssh; then
    systemctl reload ssh
elif systemctl is-active --quiet sshd; then
    systemctl reload sshd
else
    echo "ERROR: SSH service is not running."
    exit 1
fi

# ==========================================
# Completed
# ==========================================

echo
echo "=========================================="
echo " Server setup completed successfully!"
echo "=========================================="
echo
echo "Username: $USERNAME"
echo "Sudo privileges: Enabled"
echo "User password: Configured"
echo "SSH authentication: Public key only"
echo "Root SSH login: Disabled"
echo "Password SSH login: Disabled"
echo "Docker: Installed and enabled"
echo "Docker group: Assigned"
echo
echo "IMPORTANT:"
echo "Keep your current SSH session open."
echo "Test a NEW SSH connection before disconnecting."
echo
echo "SSH command:"
echo "ssh $USERNAME@YOUR_SERVER_IP"
echo
echo "Docker test:"
echo "docker run hello-world"
echo
