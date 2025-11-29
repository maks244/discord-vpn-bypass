#!/bin/fish

# Discord Network Namespace - Installation Script for Fish

set SCRIPT_DIR (dirname (realpath (status filename)))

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
if sudo cp "$SCRIPT_DIR/discord-netns-sudoers" /etc/sudoers.d/discord-netns
    sudo chmod 440 /etc/sudoers.d/discord-netns
    echo "Installed sudoers file"
else
    echo "ERROR: Failed to install sudoers file"
end

# Install desktop entries only for apps that are installed
mkdir -p ~/.local/share/applications

# Check for Discord (native or Flatpak)
if command -v discord &>/dev/null; or flatpak list 2>/dev/null | grep -q "com.discordapp.Discord"
    cp "$SCRIPT_DIR/discord-bypass.desktop" ~/.local/share/applications/
    echo "Installed Discord desktop entry"
end

# Check for Vesktop (native or Flatpak)
if command -v vesktop &>/dev/null; or flatpak list 2>/dev/null | grep -q "dev.vencord.Vesktop"
    cp "$SCRIPT_DIR/vesktop-bypass.desktop" ~/.local/share/applications/
    echo "Installed Vesktop desktop entry"
end

# Install NetworkManager dispatcher (auto-restart on network change)
if test -d /etc/NetworkManager/dispatcher.d
    sudo cp "$SCRIPT_DIR/99-discord-netns" /etc/NetworkManager/dispatcher.d/
    sudo chmod +x /etc/NetworkManager/dispatcher.d/99-discord-netns
    echo "Installed NetworkManager dispatcher for auto-restart on network change"
end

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
echo "  discord-vpn-bypass          # Auto-detect and run"
echo "  discord-vpn-bypass discord  # Run Discord"
echo "  discord-vpn-bypass vesktop  # Run Vesktop"
