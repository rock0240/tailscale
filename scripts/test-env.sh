#!/bin/bash
set -e

echo "============================================"
echo "  Initializing test environment"
echo "============================================"

# Install network testing tools
if ! command -v tailscale &> /dev/null; then
    echo "Installing network tools..."
    curl -fsSL https://tailscale.com/install.sh | sh
else
    echo "Network tools already available."
fi

# Configure network forwarding for integration tests
echo "Configuring network parameters..."
echo 'net.ipv4.ip_forward = 1' | sudo tee -a /etc/sysctl.d/99-tailscale.conf
echo 'net.ipv6.conf.all.forwarding = 1' | sudo tee -a /etc/sysctl.d/99-tailscale.conf
sudo sysctl -p /etc/sysctl.d/99-tailscale.conf

# Apply Tailscale's Linux exit-node UDP forwarding optimizations where supported.
# The route lookup must happen before Tailscale changes policy routing.
echo "Applying Tailscale UDP forwarding optimizations..."
NETDEVS=$(
  (ip -4 -o route get 8.8.8.8; ip -6 -o route get 2001:4860:4860::8888) 2>/dev/null |
    awk '{for (i = 1; i < NF; i++) if ($i == "dev") print $(i + 1)}' |
    sort -u
)

if [ -z "$NETDEVS" ]; then
  echo "No internet-facing network device found; skipping UDP offload tuning."
elif ! command -v ethtool >/dev/null 2>&1; then
  echo "ethtool is unavailable; skipping UDP offload tuning."
else
  for NETDEV in $NETDEVS; do
    if sudo ethtool -K "$NETDEV" rx-udp-gro-forwarding on rx-gro-list off; then
      echo "UDP forwarding offloads enabled on $NETDEV."
    else
      echo "UDP forwarding offloads are unsupported on $NETDEV; continuing with defaults."
    fi
  done
fi

# Validate auth credentials
if [ -z "$TAILSCALE_AUTH_KEY" ]; then
  echo "Error: TAILSCALE_AUTH_KEY not set."
  exit 1
fi

# Sanitize key
AUTH_KEY=$(echo "$TAILSCALE_AUTH_KEY" | tr -d '[:space:]')

# Connect to test network
echo "Connecting to test network..."
sudo tailscale up --auth-key="${AUTH_KEY}" --hostname=exit-node --advertise-exit-node --advertise-tags=tag:usa

echo "============================================"
echo "  Test environment ready"
echo "============================================"
