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
    wrpcap(filename, packets)
    print(f"{total_packet_count} packets have been written to {filename}")

# Define the ports and slices
ports_rx = [1, 2, 3]
slices = [(1, 0, 100, (100, 300), 10**4),      # (prio, dei, vlan_id, (min_size, max_size), traffic_size)
          (2, 0, 200, (300, 400), 10**4), 
          (3, 0, 300, (800, 1000), 10**4), 
          (4, 0, 400, (80, 120), 10**4)]     

# Define the number of packets you want per port
max_packets_per_port = 100
protocols_choice = ["ipv4"] # example: "ipv4", "ipv6"
has_vlan = "true" # example: "random", "true", "false" (all strings)
# Generate a PCAP file for each port with the same number of packets
for port_rx in ports_rx:
    generate_pcap_file(f"input_packets_port_{port_rx}.pcap", port_rx=port_rx, slices=slices, max_packets=max_packets_per_port, protocols=protocols_choice, has_vlan=has_vlan)
