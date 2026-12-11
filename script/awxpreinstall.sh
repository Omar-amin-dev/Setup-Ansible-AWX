#!/bin/bash
set -e

# Update system
sudo apt-get update -y
sudo apt-get upgrade -y

# Install basic tools
sudo apt-get install -y \
    apt-transport-https \
    ca-certificates \
    curl \
    software-properties-common \
    gnupg \
    lsb-release \
    git

# Install Python + pip
sudo apt-get install -y python3 python3-pip python3-venv

# Install Ansible via apt (avoids PEP 668 pip error)
sudo apt-get install -y ansible

# Install Node.js (NodeSource LTS, includes npm)
if ! command -v node >/dev/null 2>&1; then
  curl -fsSL https://deb.nodesource.com/setup_lts.x | sudo -E bash -
  sudo apt-get install -y nodejs
fi

# Remove old docker.io if present
sudo apt-get remove -y docker.io || true

# Install Docker via official repo (includes compose plugin) — idempotent
sudo install -m 0755 -d /etc/apt/keyrings

if [ ! -f /etc/apt/keyrings/docker.gpg ]; then
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --yes --batch --dearmor -o /etc/apt/keyrings/docker.gpg
fi
sudo chmod a+r /etc/apt/keyrings/docker.gpg

if [ ! -f /etc/apt/sources.list.d/docker.list ]; then
  echo \
    "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu \
    $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | \
    sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
fi

sudo apt-get update -y
sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

sudo systemctl enable docker
sudo systemctl start docker
sudo usermod -aG docker vagrant


# Install docker-compose v1 standalone (required by AWX 17.1.0)
if [ ! -f /usr/local/bin/docker-compose ]; then
  curl -L "https://github.com/docker/compose/releases/download/1.29.2/docker-compose-$(uname -s)-$(uname -m)" \
    -o /usr/local/bin/docker-compose
  chmod +x /usr/local/bin/docker-compose
fi

# Install Python Docker SDK (required by Ansible docker modules)
pip3 install docker==6.1.3
# Verify installs
docker --version || echo "Docker not found"
docker compose version || echo "Docker Compose not found"
python3 --version
ansible --version
git --version
node --version
npm --version

echo "Base setup complete!"

# Clone AWX Repository (idempotent)
cd /home/vagrant
if [ ! -d /home/vagrant/awx ]; then
  git clone -b 17.1.0 https://github.com/ansible/awx.git
fi
if [ ! -d /home/vagrant/awx-logos ]; then
  git clone https://github.com/ansible/awx-logos.git
fi
sudo chown -R vagrant:vagrant /home/vagrant/awx /home/vagrant/awx-logos

# Configure AWX inventory
# Configure AWX inventory
cd /home/vagrant/awx/installer

# More reliable than sed — handles empty, commented, or missing lines
python3 - <<'EOF'
import re

with open('inventory', 'r') as f:
    content = f.read()

replacements = {
    r'(^|\n)(#\s*)?admin_user\s*=.*':       '\nadmin_user=admin',
    r'(^|\n)(#\s*)?admin_password\s*=.*':   '\nadmin_password=StrongPass123!',
    r'(^|\n)(#\s*)?secret_key\s*=.*':       '\nsecret_key=SuperSecretKey123!',
    r'(^|\n)(#\s*)?pg_password\s*=.*':      '\npg_password=PostgresPass123!',
    r'(^|\n)(#\s*)?dockerhub_base\s*=.*':   '\ndockercompose_version=1.29.2',
}

for pattern, replacement in replacements.items():
    if re.search(pattern, content, re.MULTILINE):
        content = re.sub(pattern, replacement, content, flags=re.MULTILINE)
    else:
        content += f'\n{replacement.strip()}'

with open('inventory', 'w') as f:
    f.write(content)

print("Inventory updated successfully")
EOF

# Verify the values were set
echo "--- Verifying inventory values ---"
grep -E "admin_user|admin_password|secret_key|pg_password" /home/vagrant/awx/installer/inventory

# Post-install verification
echo "Checking AWX containers..."
sudo docker ps