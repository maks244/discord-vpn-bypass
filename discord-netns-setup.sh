#!/bin/bash

NAMESPACE="discord_ns"
VETH_HOST="veth-discord0"
VETH_NS="veth-discord1"
SUBNET="10.200.1"

# Retry settings for iptables lock contention
IPTABLES_MAX_RETRIES=60
IPTABLES_RETRY_DELAY=0.5

# Wrapper for iptables that retries on lock contention (common at boot)
iptables_retry() {
    local attempt=1
    local output
    local exit_code

    while [[ $attempt -le $IPTABLES_MAX_RETRIES ]]; do
        output=$(iptables "$@" 2>&1)
        exit_code=$?

        if [[ $exit_code -eq 0 ]]; then
            return 0
        fi

        # Check if it's a lock error (exit code 4 or message contains "lock")
        if [[ $exit_code -eq 4 ]] || echo "$output" | grep -qi "lock"; then
            if [[ $attempt -eq 1 ]]; then
                echo "iptables lock contention detected, retrying..." >&2
            fi
            sleep "$IPTABLES_RETRY_DELAY"
            ((attempt++))
        else
            # Not a lock error, fail immediately
            echo "$output" >&2
            return $exit_code
        fi
    done

    echo "iptables failed after $IPTABLES_MAX_RETRIES attempts (lock timeout)" >&2
    return 1
}

# Auto-detect the active physical network interface (Ethernet preferred, then WiFi)
get_interface() {
    local iface
    
    # Find all physical interfaces (exclude virtual, loopback, VPN, etc.)
    for iface in /sys/class/net/*; do
        iface=$(basename "$iface")
        
        # Skip non-physical interfaces
        [[ "$iface" == "lo" ]] && continue
        [[ "$iface" == veth* ]] && continue
        [[ "$iface" == docker* ]] && continue
        [[ "$iface" == br-* ]] && continue
        [[ "$iface" == virbr* ]] && continue
        [[ "$iface" == tailscale* ]] && continue
        [[ "$iface" == nordlynx* ]] && continue
        [[ "$iface" == wg* ]] && continue
        [[ "$iface" == tun* ]] && continue
        [[ "$iface" == tap* ]] && continue
        
        # Check if it has carrier (cable plugged / connected)
        if [[ -f "/sys/class/net/$iface/carrier" ]] && [[ $(cat "/sys/class/net/$iface/carrier" 2>/dev/null) == "1" ]]; then
            # Prefer Ethernet (usually starts with e) over WiFi (usually starts with w)
            if [[ "$iface" == e* ]]; then
                echo "$iface"
                return
            elif [[ -z "$fallback" ]]; then
                fallback="$iface"
            fi
        fi
    done
    
    # Return WiFi or whatever we found
    echo "$fallback"
}

# Detect if Tailscale is running (needs FORWARD rule insertion instead of append)
has_tailscale() {
    ip link show tailscale0 &>/dev/null || pgrep -x tailscaled &>/dev/null
}

# Detect if NordVPN is running and get bypass fwmark
get_nordvpn_bypass_mark() {
    if pgrep -x nordvpnd &>/dev/null || ip link show nordlynx &>/dev/null; then
        # Extract fwmark from ip rule (e.g., "not from all fwmark 0xe1f1 lookup 205")
        local mark
        mark=$(ip rule list | grep -oP 'not from all fwmark \K0x[0-9a-fA-F]+(?= lookup)')
        if [[ -n "$mark" ]]; then
            echo "$mark"
            return
        fi
    fi
    echo ""
}

start() {
    # Check if already running
    if ip netns list 2>/dev/null | grep -q "^${NAMESPACE}"; then
        echo "Discord namespace already running. Use 'restart' to reconfigure."
        exit 0
    fi
    
    INTERFACE=$(get_interface)
    
    if [[ -z "$INTERFACE" ]]; then
        echo "Error: No active network interface found"
        exit 1
    fi
    
    echo "Using interface: $INTERFACE"
    
    # Clean up any stale resources from previous runs
    ip link delete "$VETH_HOST" 2>/dev/null
    ip netns delete "$NAMESPACE" 2>/dev/null
    
    # Create namespace
    ip netns add "$NAMESPACE"
    
    # Create veth pair
    ip link add "$VETH_HOST" type veth peer name "$VETH_NS"
    
    # Move one end to namespace
    ip link set "$VETH_NS" netns "$NAMESPACE"
    
    # Configure host side
    ip addr add "${SUBNET}.1/24" dev "$VETH_HOST"
    ip link set "$VETH_HOST" up
    
    # Configure namespace side
    ip netns exec "$NAMESPACE" ip link set lo up
    ip netns exec "$NAMESPACE" ip addr add "${SUBNET}.2/24" dev "$VETH_NS"
    ip netns exec "$NAMESPACE" ip link set "$VETH_NS" up
    ip netns exec "$NAMESPACE" ip route add default via "${SUBNET}.1"
    
    # Enable IP forwarding
    sysctl -w net.ipv4.ip_forward=1 > /dev/null
    
    # Store the interface being used for cleanup
    echo "$INTERFACE" > "/run/discord-netns-interface"
    
    # Set up NAT (use retry wrapper to handle lock contention at boot)
    iptables_retry -t nat -A POSTROUTING -s "${SUBNET}.0/24" -o "$INTERFACE" -j MASQUERADE

    # Set up forwarding rules
    # If Tailscale is present, insert at top of chain to run before ts-forward
    if has_tailscale; then
        echo "Tailscale detected: inserting FORWARD rules at top of chain"
        iptables_retry -I FORWARD 1 -i "$VETH_HOST" -o "$INTERFACE" -j ACCEPT
        iptables_retry -I FORWARD 2 -i "$INTERFACE" -o "$VETH_HOST" -m state --state RELATED,ESTABLISHED -j ACCEPT
    else
        iptables_retry -A FORWARD -i "$VETH_HOST" -o "$INTERFACE" -j ACCEPT
        iptables_retry -A FORWARD -i "$INTERFACE" -o "$VETH_HOST" -m state --state RELATED,ESTABLISHED -j ACCEPT
    fi

    # Handle NordVPN bypass
    NORD_MARK=$(get_nordvpn_bypass_mark)
    if [[ -n "$NORD_MARK" ]]; then
        echo "NordVPN detected: applying bypass mark $NORD_MARK"
        iptables_retry -t mangle -A PREROUTING -s "${SUBNET}.0/24" -j MARK --set-mark "$NORD_MARK"
        ip rule add from "${SUBNET}.0/24" lookup main priority 50
        echo "$NORD_MARK" > "/run/discord-netns-nordmark"
    fi
    
    # Set up DNS
    mkdir -p "/etc/netns/${NAMESPACE}"
    echo "nameserver 1.1.1.1" > "/etc/netns/${NAMESPACE}/resolv.conf"
    echo "nameserver 8.8.8.8" >> "/etc/netns/${NAMESPACE}/resolv.conf"
    
    echo "Discord namespace started using $INTERFACE"
}

stop() {
    INTERFACE=$(cat /run/discord-netns-interface 2>/dev/null || echo "")
    NORD_MARK=$(cat /run/discord-netns-nordmark 2>/dev/null || echo "")
    
    # Remove iptables rules (try both with and without stored interface)
    for iface in "$INTERFACE" $(get_interface); do
        [[ -z "$iface" ]] && continue
        iptables -t nat -D POSTROUTING -s "${SUBNET}.0/24" -o "$iface" -j MASQUERADE 2>/dev/null
        iptables -D FORWARD -i "$VETH_HOST" -o "$iface" -j ACCEPT 2>/dev/null
        iptables -D FORWARD -i "$iface" -o "$VETH_HOST" -m state --state RELATED,ESTABLISHED -j ACCEPT 2>/dev/null
    done
    
    # Remove NordVPN bypass rules if they were set
    if [[ -n "$NORD_MARK" ]]; then
        iptables -t mangle -D PREROUTING -s "${SUBNET}.0/24" -j MARK --set-mark "$NORD_MARK" 2>/dev/null
    fi
    # Also try to clean up ip rule regardless
    ip rule del from "${SUBNET}.0/24" lookup main priority 50 2>/dev/null
    
    # Delete veth (automatically removes pair)
    ip link delete "$VETH_HOST" 2>/dev/null
    
    # Delete namespace
    ip netns delete "$NAMESPACE" 2>/dev/null
    
    # Cleanup
    rm -rf "/etc/netns/${NAMESPACE}" 2>/dev/null
    rm -f /run/discord-netns-interface 2>/dev/null
    rm -f /run/discord-netns-nordmark 2>/dev/null
    
    echo "Discord namespace stopped"
}

status() {
    if ip netns list | grep -q "^${NAMESPACE}"; then
        INTERFACE=$(cat /run/discord-netns-interface 2>/dev/null || echo "unknown")
        echo "Discord namespace is running (using $INTERFACE)"
        echo ""
        echo "Namespace interface:"
        ip netns exec "$NAMESPACE" ip addr show "$VETH_NS"
        echo ""
        echo "Testing connectivity..."
        if ip netns exec "$NAMESPACE" ping -c 1 -W 2 1.1.1.1 &>/dev/null; then
            echo "✓ Internet connectivity OK"
        else
            echo "✗ No internet connectivity"
        fi
    else
        echo "Discord namespace is not running"
    fi
}

case "$1" in
    start)
        start
        ;;
    stop)
        stop
        ;;
    restart)
        stop
        sleep 1
        start
        ;;
    status)
        status
        ;;
    *)
        echo "Usage: $0 {start|stop|restart|status}"
        exit 1
        ;;
esac
