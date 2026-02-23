#!/bin/bash

# Interfaces to assign (adjust if needed)
ETH_INTERFACES=(eth2 eth3 eth4 eth5)
NAMESPACES=(ns1 ns2 ns3 ns4)

# Clean up existing namespaces and links
cleanup() {
    echo "[*] Cleaning up..."
    for ns in "${NAMESPACES[@]}"; do
        ip netns delete "$ns" 2>/dev/null
    done
    sleep 1
    for i in {2..9}; do
        ip link set dev eth$i down
        ip link set dev eth$i up
    done
    for iface in "${ETH_INTERFACES[@]}"; do
        ip link set "$iface" down 2>/dev/null
        ip link set "$iface" nomaster 2>/dev/null
        ip link del "$iface" 2>/dev/null
        ip link set dev "$iface" down 2>/dev/null
    done
}

# Set all ifaces up
setup_ifaces () {
    echo "[*] Setting up ifaces"
    for iface in "${ETH_INTERFACES[@]}"; do
        ip link set dev "$iface" up 2>/dev/null
        ip link set dev "$iface" mtu 9000 2>/dev/null
    done
}

# Create namespaces and assign interfaces
setup_namespaces() {
    for i in "${!NAMESPACES[@]}"; do
        ns="${NAMESPACES[$i]}"
        iface="${ETH_INTERFACES[$i]}"

        echo "[*] Setting up namespace $ns with interface $iface"

        ip netns add "$ns"
        ip link set "$iface" netns "$ns"
        ip netns exec "$ns" ethtool -G "$iface" rx 16384
        ip netns exec "$ns" ethtool -G "$iface" tx 32768
        ip netns exec "$ns" ip link set "$iface" up
        ip netns exec "$ns" bash -c "echo 1 > /proc/sys/net/ipv6/conf/${iface}/disable_ipv6"
    done
}

# Create VLANs in namespaces
setup_vlans() {
    declare -A VLAN_MAP=(
        [ns1]="0 1 2 3 4 5 6 7 8 9 10 11"
        [ns2]="0 1 2 3"
        [ns3]="4 5 6 7"
        [ns4]="8 9 10 11"
    )

    for i in "${!NAMESPACES[@]}"; do
        ns="${NAMESPACES[$i]}"
        base_iface="${ETH_INTERFACES[$i]}"

        for vlan in ${VLAN_MAP[$ns]}; do
            vlan_iface="${base_iface}.${vlan}"

            echo "[*] Creating VLAN $vlan in $ns as $vlan_iface"

            ip netns exec "$ns" ip link add link "$base_iface" name "$vlan_iface" type vlan id "$vlan"
            ip netns exec "$ns" ip link set "$vlan_iface" up

            # Assign IP address like 192.168.VLAN.NS, e.g., 192.168.0.10, 192.168.0.20
            ipaddr="192.168.${vlan}.$(((i+1)*10))/24"
            ip netns exec "$ns" ip addr add "$ipaddr" dev "$vlan_iface"

            # Disable IPv6
            ip netns exec "$ns" bash -c "echo 1 > /proc/sys/net/ipv6/conf/${vlan_iface}/disable_ipv6"
        done
    done
}

### Main
cleanup
setup_ifaces
setup_namespaces
setup_vlans

echo "[*] Setup complete."
