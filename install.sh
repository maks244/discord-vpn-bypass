#!/bin/bash

# Discord Network Namespace - Installation Script

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "Installing Discord VPN Bypass..."
echo "Using files from: $SCRIPT_DIR"

# Copy main script
sudo cp "$SCRIPT_DIR/discord-netns-setup.sh" /usr/local/bin/
sudo chmod +x /usr/local/bin/discord-netns-setup.sh

# Copy launcher script
sudo cp "$SCRIPT_DIR/discord-vpn-bypass" /usr/local/bin/
sudo chmod +x /usr/local/bin/discord-vpn-bypass

# Install systemd service
sudo cp "$SCRIPT_DIR/discord-netns.service" /etc/systemd/system/

# Install sudoers file (allows passwordless execution)
sudo cp "$SCRIPT_DIR/discord-netns-sudoers" /etc/sudoers.d/discord-netns
sudo chmod 440 /etc/sudoers.d/discord-netns

# Install desktop entries only for apps that are installed
mkdir -p ~/.local/share/applications

# Check for Discord (native or Flatpak)
if command -v discord &>/dev/null || flatpak list 2>/dev/null | grep -q "com.discordapp.Discord"; then
    cp "$SCRIPT_DIR/discord-bypass.desktop" ~/.local/share/applications/
    echo "Installed Discord desktop entry"
fi

# Check for Vesktop (native or Flatpak)
if command -v vesktop &>/dev/null || flatpak list 2>/dev/null | grep -q "dev.vencord.Vesktop"; then
    cp "$SCRIPT_DIR/vesktop-bypass.desktop" ~/.local/share/applications/
    echo "Installed Vesktop desktop entry"
fi

# Install NetworkManager dispatcher (auto-restart on network change)
if [[ -d /etc/NetworkManager/dispatcher.d ]]; then
    sudo cp "$SCRIPT_DIR/99-discord-netns" /etc/NetworkManager/dispatcher.d/
    sudo chmod +x /etc/NetworkManager/dispatcher.d/99-discord-netns
    echo "Installed NetworkManager dispatcher for auto-restart on network change"
fi

# Reload systemd and enable service
sudo systemctl daemon-reload
sudo systemctl enable discord-netns.service
sudo systemctl start discord-netns.service

echo ""
echo "Installation complete!"
echo ""
echo "Checking status..."
sudo systemctl status discord-netns.service --no-pager
echo ""
echo "Testing connectivity from namespace..."
sudo ip netns exec discord_ns ping -c 2 1.1.1.1
echo ""
echo "Your IP from the namespace (should be your real IP, not VPN):"
sudo ip netns exec discord_ns curl -s ifconfig.me
echo ""
echo ""
echo "Usage:"
echo "  discord-vpn-bypass discord   # Run Discord"
echo "  discord-vpn-bypass vesktop   # Run Vesktop"
