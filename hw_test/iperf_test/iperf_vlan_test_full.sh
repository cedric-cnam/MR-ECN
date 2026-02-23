#!/bin/bash

set -e

## test parameters
SERVER_NS="ns1"
CLIENT_NAMESPACES=("ns2" "ns3" "ns4")
CLIENT_SUFFIXES=(20 30 40)  # Suffix per namespace (ns2, ns3, ns4)
SERVER_SUFFIX=10

VLAN_GROUPS=(
    "0 1 2 3" #"0 1 2 3"   # VLANs for ns2
    "4 5 6 7"   # VLANs for ns3
    "8 9 10 11" # VLANs for ns4
)

CLIENT_MASK="100"  # Activate ns2/ns3/ns4 based on bitmask

VLAN_DATA=(
    "0  1500    3000"
    "1  1500    3000"
    "2  1500    3000"
    "3  1500    3000"
    "4  1500    3000"
    "5  1500    3000"
    "6  1500    3000"
    "7  1500    3000"
    "8  1500    3000"
    "9  1500    3000"
    "10 1500    3000"
    "11 1500    3000"
)

# Build maps
declare -A VLAN_TO_BW
declare -A VLAN_TO_MTU

for entry in "${VLAN_DATA[@]}"; do
    read -r vlan bw mtu <<< "$entry"
    VLAN_TO_BW[$vlan]="$bw"
    VLAN_TO_MTU[$vlan]="$mtu"
done

## test run

# Ensure iperf3 exists
command -v iperf3 >/dev/null || { echo "iperf3 not found. Install it first."; exit 1; }

# Cleanup function to stop lingering iperf3 processes
cleanup_servers() {
    ip netns exec "$SERVER_NS" pkill -f iperf3 2>/dev/null || true
}
trap cleanup_servers EXIT

# Start iperf3 servers
echo "[*] Starting iperf3 servers in $SERVER_NS..."
for group in "${VLAN_GROUPS[@]}"; do
    for vlan in $group; do
        server_ip="192.168.${vlan}.${SERVER_SUFFIX}"
        ip netns exec "$SERVER_NS" nohup iperf3 -s -B "$server_ip" > "logs/iperf_vlan${vlan}.log" 2>&1 &
        #ip netns exec "$SERVER_NS" nohup iperf3 -s -B "$server_ip" > /dev/null 2>&1 &
    done
done
sleep 1

# Start iperf3 clients
echo "[*] Running iperf3 clients..."
CLIENT_PIDS=()
for i in "${!CLIENT_NAMESPACES[@]}"; do
    ns="${CLIENT_NAMESPACES[$i]}"
    vlan_range=(${VLAN_GROUPS[$i]})
    client_suffix="${CLIENT_SUFFIXES[$i]}"
    bit="${CLIENT_MASK:$i:1}"

    if [ "$bit" = "1" ]; then
        echo "[*] Starting clients in $ns..."
        for vlan in "${vlan_range[@]}"; do
            server_ip="192.168.${vlan}.${SERVER_SUFFIX}"
            client_ip="192.168.${vlan}.${client_suffix}"
            bw="${VLAN_TO_BW[$vlan]}"
            mtu="${VLAN_TO_MTU[$vlan]}"

            if [[ -z "$bw" || -z "$mtu" ]]; then
                echo "[!] Skipping VLAN $vlan: no bandwidth/MTU defined."
                continue
            fi

            echo "[+] VLAN $vlan: $client_ip → $server_ip | Rate: $bw | MTU: $mtu"

            ip netns exec "$ns" iperf3 -c "$server_ip" -B "$client_ip" -V -t 5 -M 6000 -b "$bw"M > /dev/null 2>&1 &      #   "$mtu" 
            #ip netns exec "$ns" iperf3 -c "$server_ip" -B "$client_ip" -V -t 5 -b "$bw"M -u > /dev/null 2>&1 &
            CLIENT_PIDS+=($!)
        done
    else
        echo "[*] Skipping $ns (disabled by mask)"
    fi
done

# Wait for all background jobs (client tests) to finish
for pid in "${CLIENT_PIDS[@]}"; do
    wait "$pid"
done

echo -e "\n[*] iperf3 test results:"


# Read logs only from VLANs of active client namespaces
for i in "${!CLIENT_NAMESPACES[@]}"; do
    vlan_range=(${VLAN_GROUPS[$i]})
    bit="${CLIENT_MASK:$i:1}"

    if [ "$bit" = "1" ]; then
        for vlan in "${vlan_range[@]}"; do
            logfile="logs/iperf_vlan${vlan}.log"
            if [ -f "$logfile" ]; then
                echo "--- VLAN $vlan ---"
                grep -E '^\[SUM\] +0\.00-.* sec' "$logfile" || grep -E '^\[ *[0-9]+\] +0\.00-.* sec' "$logfile" | tail -1
                echo
            fi
        done
    fi
done

