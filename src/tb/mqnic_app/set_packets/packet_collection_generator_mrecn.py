'''
Add custom extension to Explicit Congestion Notification field, 
using the entire DSCP field, since different CoS are already 
identified by VLAN tags (as slices).

+-+-+-+-+-+-+-+-+-+-+-+-+
|       DSCP     | ECN  |
|     6 bits     | 2 b  |
+-+-+-+-+-+-+-+-+-+-+-+-+

becomes

+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
| MRCE | Resource ID | Cong Sev |  ECN  |
| (1 b)|   (2 bits)  | (3 bits) | (2 b) |
+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+

- MRCE: Multi-Resource Congestion Experienced, used to notify the presence of congestion in the RAN.
- Resource ID: specifies the resource experiencing congestion. (00) Radio Blocks, (01) Bandwidth, (10) vCPU, (11) RAM.
- Cong Sev: Congestion Severity, expresses the magnitude of the congestion and can be used by the cascading 
            data plane equipment to dynamically adjust their allocation.
'''

from scapy.all import *
import random
# import secrets
from typing import List, Tuple

conf.route6.resync()
def generate_unicast_mac() -> str:
    """Generate a unicast MAC address."""
    # mac = [secrets.randbelow(256) for _ in range(6)]
    mac = [random.randint(0x00, 0xff) for _ in range(6)]
    
    # Ensure it's a unicast address by clearing the multicast bit (LSB of the first byte)
    mac[0] = mac[0] & 0b11111110
    
    return ":".join(f"{byte:02x}" for byte in mac)

def generate_random_payload(size: int) -> bytes:
    """Generate a random payload of the specified size."""
    return random.randbytes(size)

def create_packet(src_mac: str, dest_mac: str, is_ipv6: bool, has_vlan: bool, tci_priority: int, dei: int, vlan_id: int, payload_size: int) -> Ether:
    
    if is_ipv6:
        packet = Ether(src=src_mac, dst=dest_mac) / IPv6() / UDP(sport=80, dport=80) / Raw(RandString(size=payload_size))
    else:
        packet = Ether(src=src_mac, dst=dest_mac) / IP() / UDP(sport=80, dport=80) / Raw(RandString(size=payload_size))

    if has_vlan:
        packet = Ether(src=src_mac, dst=dest_mac) / Dot1Q(prio=tci_priority, vlan=vlan_id) / packet.payload

    return packet
  
def generate_packets(port_rx: int, slice: Tuple[int, int, int, Tuple[int, int], int], max_packets: int, protocols: List[str], has_vlan: str) -> List[Ether]:

    total_bytes = 0
    max_bytes = slice[4]
    packets = []
    
    while ((total_bytes < max_bytes) and (len(packets) < max_packets))  :

        selected_protocol = random.choice(protocols)
        
        # Ethernet fields
        src_mac = (f"55:55:55:55:55:0{port_rx}") # Insert the port_rx in the src mac
        dest_mac = "55:55:55:55:55:44"           # Let's suppose the scheduler has this mac address

        # Dot1Q fields
        if has_vlan == "random":
            vlan_enabled = random.choice([True, False])
        else:
            vlan_enabled = has_vlan == "true"
        tci_priority = slice[0]
        dei = slice[1]
        vlan_id = slice[2]

        # IP and Payload
        selected_protocol = random.choice(protocols)
        is_ipv6 = (selected_protocol == "ipv6")
        # Generate a random payload of the specified size
        payload_size = random.randint(slice[3][0], slice[3][1])

        # generate packet
        packet = create_packet(src_mac, dest_mac, is_ipv6, vlan_enabled, tci_priority, dei, vlan_id, payload_size)
        
        # Add the packet to the list
        packets.append(packet)
        total_bytes += len(packet)
    
    return packets

def generate_pcap_file(filename: str, port_rx: int = 1, slices: List[Tuple[int, int, int, Tuple[int, int], int]] = [(1, 0, 100, (100, 200))], max_packets: int = 100, protocols: List[str] = ["ipv4", "ipv6"], has_vlan: str = "random"):
    """Generate a PCAP file containing packets with random destinations and sizes."""
    packets = []
    total_packet_count = 0
    packets_per_slice = max_packets // len(slices)

    # Loop over each slice and generate the packets
    for slice in slices:
        packets_tmp = generate_packets(port_rx, slice, packets_per_slice, protocols, has_vlan)
        packets.extend(packets_tmp)
        total_packet_count += len(packets_tmp)

    random.shuffle(packets)

    # Introduce MRECN in one of the packets
    mrecn_packet = packets[len(packets) // 2]

    # Modify the DSCP field with the custom MRECN field
    # DSCP is the upper 6 bits of the 8-bit ToS field. We set the ToS field with DSCP << 2.
    mrce_field = '1' #'1'
    res_id_field = '00'
    cong_sev_field = '010'
    new_mrecn_field = int(mrce_field+res_id_field+cong_sev_field,2)

    if IP in mrecn_packet:
        mrecn_packet[IP].tos = (new_mrecn_field << 2) | (mrecn_packet[IP].tos & 0b11)
    elif IPv6 in packet:
        mrecn_packet[IPv6].tc = (new_mrecn_field << 2) | (mrecn_packet[IPv6].tc & 0b11)
    else:
        print("No IP layer found in the middle packet")

    wrpcap(filename, packets)
    print(f"{total_packet_count} packets have been written to {filename}")

# Define the ports and slices
TRAFFIC_SIZE = 10**4
ports_rx = [1, 2, 3, 4, 5, 6, 7, 8]
slices = [
    (1, 0, 0, (100, 300),  1*TRAFFIC_SIZE),      # (prio, dei, vlan_id, (min_size, max_size), traffic_size)
    (2, 0, 1, (300, 400),  1*TRAFFIC_SIZE), 
    (3, 0, 2, (800, 1000), 1*TRAFFIC_SIZE), 
    (4, 0, 3, (80, 120),   1*TRAFFIC_SIZE),
    (1, 0, 4, (100, 300),  1*TRAFFIC_SIZE),
    (2, 0, 5, (300, 400),  1*TRAFFIC_SIZE), 
    (3, 0, 6, (800, 1000), 1*TRAFFIC_SIZE), 
    (4, 0, 7, (80, 120),   1*TRAFFIC_SIZE),
    (1, 0, 8, (100, 300),  1*TRAFFIC_SIZE),
    (2, 0, 0, (300, 400),  1*TRAFFIC_SIZE), 
    (3, 0, 10, (800, 1000), 1*TRAFFIC_SIZE), 
    (4, 0, 11, (80, 120),   1*TRAFFIC_SIZE),
    (1, 0, 12, (100, 300),  1*TRAFFIC_SIZE),
    (2, 0, 13, (300, 400),  1*TRAFFIC_SIZE), 
    (3, 0, 14, (800, 1000), 1*TRAFFIC_SIZE), 
    (4, 0, 15, (80, 120),   1*TRAFFIC_SIZE)
]  
slices = [
    (1, 0, 0, (100, 300),  1*TRAFFIC_SIZE),      # (prio, dei, vlan_id, (min_size, max_size), traffic_size)
    (2, 0, 1, (300, 400),  1*TRAFFIC_SIZE), 
    (3, 0, 2, (800, 1000), 1*TRAFFIC_SIZE), 
    (4, 0, 3, (80, 120),   1*TRAFFIC_SIZE),
    (1, 0, 4, (100, 300),  1*TRAFFIC_SIZE),
    (2, 0, 5, (300, 400),  1*TRAFFIC_SIZE), 
    (3, 0, 6, (800, 1000), 1*TRAFFIC_SIZE), 
    (4, 0, 7, (80, 120),   1*TRAFFIC_SIZE)
]  

# Define the number of packets you want per port
max_packets_per_port = 1000
protocols_choice = ["ipv4"] # example: "ipv4", "ipv6"
has_vlan = "true" # example: "random", "true", "false" (all strings)
# Generate a PCAP file for each port with the same number of packets
for port_rx in ports_rx:
    generate_pcap_file(f"input_packets_port_{port_rx}.pcap", port_rx=port_rx, slices=slices, max_packets=max_packets_per_port, protocols=protocols_choice, has_vlan=has_vlan)
