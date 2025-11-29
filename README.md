# Discord VPN Bypass

Run Discord or Vesktop outside your VPN tunnel while keeping the rest of your system protected.

This creates a network namespace that routes traffic through your physical network interface (Ethernet/WiFi), bypassing VPN routing.

## Features

- Supports both native packages and Flatpak installations
- Auto-detects active network interface (prefers Ethernet over WiFi)
- Auto-restarts when switching networks (NetworkManager)
- Tested with NordVPN (auto-detects and applies bypass)
- May work with other VPNs (uses network namespace routing)
- Works with Tailscale (auto-detects and adjusts firewall rules)
- Supports both Discord and Vesktop
- Systemd service for persistence across reboots
- Handles boot-time race conditions with iptables lock retry

## Requirements

- Linux (systemd)
- `iptables`
- Discord (native or Flatpak) or Vesktop 
## Installation

### Quick Install (Bash)

```bash
git clone https://github.com/maks244/discord-vpn-bypass.git
cd discord-vpn-bypass
chmod +x install.sh
./install.sh
```

### Quick Install (Fish)

```fish
git clone https://github.com/maks244/discord-vpn-bypass.git
cd discord-vpn-bypass
chmod +x install.fish
./install.fish
```

The installer automatically detects which apps you have installed and creates new desktop entries for them.

### Manual Install

```bash
# Copy scripts
sudo cp discord-netns-setup.sh /usr/local/bin/
sudo cp discord-vpn-bypass /usr/local/bin/
sudo chmod +x /usr/local/bin/discord-netns-setup.sh
sudo chmod +x /usr/local/bin/discord-vpn-bypass

# Install systemd service
sudo cp discord-netns.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now discord-netns.service

# Optional: passwordless sudo
sudo cp discord-netns-sudoers /etc/sudoers.d/discord-netns
sudo chmod 440 /etc/sudoers.d/discord-netns

# Optional: desktop entries (copy only for apps you have installed)
cp discord-bypass.desktop ~/.local/share/applications/
cp vesktop-bypass.desktop ~/.local/share/applications/
```

## Usage

```bash
# Auto-detect and run (prefers Vesktop if both installed)
discord-vpn-bypass

# Run Discord (native or Flatpak, auto-detected)
discord-vpn-bypass discord

# Run Vesktop (native or Flatpak, auto-detected)
discord-vpn-bypass vesktop
```

Or launch from your application menu (Discord/Vesktop with "VPN Bypass" suffix).

### Supported Installations

The launcher automatically detects:
- Native Discord (`discord` command)
- Native Vesktop (`vesktop` command)
- Flatpak Discord (`com.discordapp.Discord`)
- Flatpak Vesktop (`dev.vencord.Vesktop`)

## Managing the Service

```bash
# Check status
sudo systemctl status discord-netns.service

# Restart (e.g., after switching networks)
sudo systemctl restart discord-netns.service

# Stop
sudo systemctl stop discord-netns.service

# View detailed status
sudo /usr/local/bin/discord-netns-setup.sh status
```

## How It Works

1. Creates a network namespace (`discord_ns`)
2. Sets up a virtual ethernet pair to connect it to the host
3. Configures NAT to route traffic through your physical interface
4. Applies VPN-specific bypasses:
   - **NordVPN**: Marks packets to bypass routing rules
   - **Tailscale**: Inserts firewall rules before Tailscale's chain
5. Apps launched in the namespace use your real IP, not the VPN

## Troubleshooting

### Discord won't connect after switching networks

The namespace auto-restarts when you switch between WiFi/Ethernet, but Discord itself doesn't reconnect automatically. Close and reopen Discord/Vesktop manually after switching networks. 

### No internet in namespace

```bash
# Check connectivity
sudo ip netns exec discord_ns ping -c 2 1.1.1.1

# Check which interface is being used
cat /run/discord-netns-interface

# Restart the service
sudo systemctl restart discord-netns.service
```

### Verify you're bypassing VPN

```bash
# Should show your real IP, not VPN IP
sudo ip netns exec discord_ns curl -s ifconfig.me
```

### Check for duplicate rules (if you ran setup multiple times)

```bash
# List rules
ip rule list | grep "10.200.1.0/24"

# Remove duplicates (run until "No such file or directory")
sudo ip rule del from 10.200.1.0/24 lookup main priority 50
```

## Uninstall

```bash
sudo systemctl disable --now discord-netns.service
sudo rm /usr/local/bin/discord-netns-setup.sh
sudo rm /usr/local/bin/discord-vpn-bypass
sudo rm /etc/systemd/system/discord-netns.service
sudo rm /etc/sudoers.d/discord-netns
sudo rm /etc/NetworkManager/dispatcher.d/99-discord-netns
rm ~/.local/share/applications/discord-bypass.desktop
rm ~/.local/share/applications/vesktop-bypass.desktop
```

## License

MIT
