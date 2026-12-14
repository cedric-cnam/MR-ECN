#!/bin/bash

set -e

SERVER_NS="ns1"
CLIENT_NAMESPACES=("ns2 "ns3" "ns4")      #("ns2" "ns3" "ns4")
CLIENT_IFACES=("eth3" "eth4" "eth5")
PCAP_FILES=("ns2_tcpreplay_single_vlan.pcap" "ns3_tcpreplay_single_vlan.pcap" "ns4_tcpreplay_single_vlan.pcap")     # ns2_tcpreplay_single_vlan
INTERFACE="eth2"  # Interface inside ns1 to capture on (adjust if needed)
REPLAY_DURATIONS=(10 10 10)

CAPTURE_DIR="pcap_traces"
mkdir -p "$CAPTURE_DIR"

# Validate tools
for cmd in tcpreplay tcpdump ip; do
    command -v $cmd >/dev/null || { echo "$cmd not found. Please install it."; exit 1; }
done


# Kill any previous tcpdump processes
cleanup_tcpdump() {
    ip netns exec "$SERVER_NS" pkill -f tcpdump || true
}
trap cleanup_tcpdump EXIT

# Start tcpdump in ns1
CAP_FILE="$CAPTURE_DIR/capture_ns1_$(date +%s).pcap"
echo "[*] Starting tcpdump in $SERVER_NS on interface $INTERFACE..."
ip netns exec "$SERVER_NS" tcpdump -s 96 -G 15 -W 1 -i "$INTERFACE" -w "$CAP_FILE" > /dev/null 2>&1 &

sleep 1  # Let tcpdump settle
# Run tcpreplay in each namespace concurrently
PIDS=()
for i in "${!CLIENT_NAMESPACES[@]}"; do
    ns="${CLIENT_NAMESPACES[$i]}"
    iface="${CLIENT_IFACES[$i]}"
    duration="${REPLAY_DURATIONS[$i]}"
    pcap="pcap_traces/${PCAP_FILES[$i]}"

    if [ ! -f "$pcap" ]; then
        echo "[!] Skipping $ns — missing pcap file: $pcap"
        continue
    fi

    echo "[*] Replaying $pcap in $ns..."
    ip netns exec "$ns" tcpreplay --intf1="$iface" --loop=100000 --duration="$duration" -M 1500 --preload-pcap --maxsleep=1 "$pcap" &     # --maxsleep=1 --preload-pcap -M 5000 --netmap --topspeed
    PIDS+=($!)
    #sleep 2
done

# After 5 seconds, send MR-ECN packets
#sleep 5
#
#VLANS=(0 4 8)
#SEVERITY=(1 2 3)
#
#for i in "${!CLIENT_NAMESPACES[@]}"; do
#    NS="${CLIENT_NAMESPACES[$i]}"
#    IFACE="${CLIENT_IFACES[$i]}"
#    VLAN="${VLANS[$i]}"
#    SEV="${SEVERITY[$i]}"
#    DST_IP="192.168.${VLAN}.10"
#    SRC_IP="192.168.${VLAN}.$(( (i + 2) * 10 ))"
#
#    echo "[*] Sending MR-ECN packet in $NS on $IFACE (VLAN $VLAN, severity $SEV)..."
#
#    ip netns exec "$NS" python3 - <<EOF
#from scapy.all import *
#
#mrce_field = '1'
#res_id_field = '00'
#cong_sev_field = format($SEV, '03b')
#new_mrecn_field = int(mrce_field + res_id_field + cong_sev_field, 2) << 2
#
#pkt = Ether(dst="ff:ff:ff:ff:ff:ff", src="00:11:22:33:44:55") / \
#      Dot1Q(vlan=$VLAN) / \
#      IP(dst="$DST_IP", src="$SRC_IP", tos=new_mrecn_field) / \
#      UDP(dport=1234, sport=1234) / \
#      b"MRECN"
#
#sendp(pkt, iface="$IFACE", verbose=False)
#EOF
#
#done

# Wait for all tcpreplay jobs to finish
for pid in "${PIDS[@]}"; do
    wait "$pid"
done

echo "[*] Capture saved to: $CAP_FILE"

