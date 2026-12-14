#!/bin/bash

set -e

SERVER_NS="ns1"
CLIENT_NS="ns2"
VLAN_RANGE=(0 1 2 3)
SERVER_SUFFIX=10
CLIENT_SUFFIX=20

# Ensure iperf3 exists
command -v iperf3 >/dev/null || { echo "iperf3 not found. Install it first."; exit 1; }

# Cleanup function to stop lingering iperf3 processes
cleanup_servers() {
    ip netns exec "$SERVER_NS" pkill -f iperf3 2>/dev/null || true
}
trap cleanup_servers EXIT

# Start all iperf3 servers in background inside ns1
echo "[*] Starting iperf3 servers in $SERVER_NS..."
for vlan in "${VLAN_RANGE[@]}"; do
    server_ip="192.168.${vlan}.${SERVER_SUFFIX}"
    ip netns exec "$SERVER_NS" nohup iperf3 -s -B "$server_ip" > /dev/null 2>&1 &
done
sleep 1  # Give servers a moment to bind

# Start all iperf3 clients in ns2 in parallel
echo "[*] Running iperf3 clients in $CLIENT_NS..."
for vlan in "${VLAN_RANGE[@]}"; do
    server_ip="192.168.${vlan}.${SERVER_SUFFIX}"
    client_ip="192.168.${vlan}.${CLIENT_SUFFIX}"
    echo "[+] VLAN $vlan: $client_ip → $server_ip"

    # ip netns exec "$CLIENT_NS" iperf3 -c "$server_ip" -B "$client_ip" -t 20 -b 5M -R -u
    #ip netns exec "$CLIENT_NS" iperf3 -c "$server_ip" -B "$client_ip" -t 10 -u -b 700M > "iperf_vlan${vlan}.log" 2>&1 &
    ip netns exec "$CLIENT_NS" iperf3 -c "$server_ip" -B "$client_ip" -t 20 -M 1450 -b 700M > "iperf_vlan${vlan}.log" 2>&1 &
    CLIENT_PIDS+=($!)
done

# Wait for all background jobs (client tests) to finish
for pid in "${CLIENT_PIDS[@]}"; do
    wait "$pid"
done

# Show results
echo -e "\n[*] iperf3 test results:"
for vlan in "${VLAN_RANGE[@]}"; do
    echo "--- VLAN $vlan ---"
    grep -E '^\[ *[0-9]+\] +0\.00-.* sec' "iperf_vlan${vlan}.log" | tail -2
    echo
done

