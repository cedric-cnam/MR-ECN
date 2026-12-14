#!/bin/bash

set -e

SERVER_NS="ns1"
CLIENT_NAMESPACES=("ns2" "ns3" "ns4")
CLIENT_SUFFIXES=(20 30 40)  # Suffix per namespace (ns2, ns3, ns4)
SERVER_SUFFIX=10

# VLAN to namespace mapping (vlan index → client ns index)
# e.g., VLAN 0 → ns2 (index 0), VLAN 4 → ns3 (index 1)
declare -A VLAN_TO_NS_IDX=(
    [0]=0 [1]=0 [2]=0 [3]=0
    [4]=1 [5]=1 [6]=1 [7]=1
    [8]=2 [9]=2 [10]=2 [11]=2
)

# Activation batches: Each batch defines a time delay and a list of VLANs
# Format: "delay:vlan vlan vlan"
ACTIVATION_BATCHES=(
    "0:0 1 2"
    "10:3 4 5 6 7 8 9 10 11"
)

# Ensure iperf3 exists
command -v iperf3 >/dev/null || { echo "iperf3 not found. Install it first."; exit 1; }

# Cleanup function to stop lingering iperf3 processes
cleanup_servers() {
    ip netns exec "$SERVER_NS" pkill -f iperf3 2>/dev/null || true
}
trap cleanup_servers EXIT

mkdir -p logs

echo "[*] Starting iperf3 servers in $SERVER_NS..."
for vlan in "${!VLAN_TO_NS_IDX[@]}"; do
    server_ip="192.168.${vlan}.${SERVER_SUFFIX}"
    ip netns exec "$SERVER_NS" nohup iperf3 -s -B "$server_ip" > /dev/null 2>&1 &
done
sleep 1

CLIENT_PIDS=()

for batch in "${ACTIVATION_BATCHES[@]}"; do
    delay="${batch%%:*}"
    vlan_list="${batch#*:}"
    IFS=' ' read -r -a vlans <<< "$vlan_list"

    sleep "$delay"
    echo "[*] Activating VLANs: ${vlans[*]} at t=$delay"
    for vlan in "${vlans[@]}"; do
        ns_index="${VLAN_TO_NS_IDX[$vlan]}"
        ns="${CLIENT_NAMESPACES[$ns_index]}"
        client_suffix="${CLIENT_SUFFIXES[$ns_index]}"
        server_ip="192.168.${vlan}.${SERVER_SUFFIX}"
        client_ip="192.168.${vlan}.${client_suffix}"

        echo "[+] VLAN $vlan: $client_ip → $server_ip (via $ns)"
        #ip netns exec "$ns" iperf3 -c "$server_ip" -B "$client_ip" -t 20 -M 1450 -b 600M --json \
        #    > "logs/iperf_vlan${vlan}.json" 2>&1 &

        ip netns exec "$ns" iperf3 -c "$server_ip" -B "$client_ip" -V -t 5 -M 1400 -b 500M \
            > "logs/iperf_vlan${vlan}.log" 2>&1 &
        CLIENT_PIDS+=($!)
    done
done

# Wait for actual iperf3 client jobs
for pid in "${CLIENT_PIDS[@]}"; do
    wait "$pid"
done


echo -e "\n[*] iperf3 test results:"
for logfile in logs/iperf_vlan*.log; do
    vlan_num=$(echo "$logfile" | grep -oP 'vlan\K[0-9]+')
    if [ -f "$logfile" ]; then
        echo "--- VLAN $vlan_num ---"
        grep -E '^\[SUM\] +0\.00-.* sec' "$logfile" || grep -E '^\[ *[0-9]+\] +0\.00-.* sec' "$logfile" | tail -2
        echo
    fi
done
