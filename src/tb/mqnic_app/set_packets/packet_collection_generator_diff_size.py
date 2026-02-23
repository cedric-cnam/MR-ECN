from scapy.all import Ether, IP, wrpcap
import random
  
def generate_packets(dest_mac, port_rx, cos, max_bytes):
    port_hex = f"{port_rx:02x}"
    total_bytes = 0
    count = 0
    packets = []
    
    while total_bytes < max_bytes:
        """Generate src MAC addresses in sequence, incorporating the rx port number and class of service."""
        src_mac = f"{port_hex}:00:00:{cos%256:02x}:{count//256:02x}:{count%256:02x}"
        
        """Different size distributions for different classes of service"""
        if (dest_mac == "55:55:55:55:55:03"):
            payload_size = random.randint(60, 150)
        elif (dest_mac == "55:55:55:55:55:02"):
            payload_size = random.randint(100, 500)
        elif (dest_mac == "55:55:55:55:55:01"):
            payload_size = random.randint(150, 1000)
        else:
            payload_size = 20
        
        # Generate a random payload of the specified size
        payload = bytes(random.getrandbits(8) for _ in range(payload_size))
        
        # Create the packet
        packet = Ether(dst=dest_mac, src=src_mac) / IP(dst="192.168.1.2") / payload
        
        # Add the packet to the list
        packets.append(packet)
        
        # Update the total byte count (Ethernet frame adds 14 bytes for header)
        total_bytes += len(packet)
        
        # Check if the next packet would exceed the byte limit
        if total_bytes + payload_size + 14 > max_bytes:
            remaining_bytes = max_bytes - total_bytes - 14
            # Create the last packet with the remaining payload size
            payload = bytes(random.getrandbits(8) for _ in range(remaining_bytes))
            packet = Ether(dst=dest_mac, src=src_mac) / IP(dst="192.168.1.2") / payload
            packets.append(packet)
            total_bytes += len(packet)
            break
        
        # Increment counter
        count += 1
    
    return packets, count

def generate_pcap_file(filename, distribution=None, port_rx=1, classes_of_service=1):
    """Génère un fichier PCAP contenant des paquets avec des destinations et tailles aléatoires."""
    packets = []
    count = 0

    max_bytes = 10**4 #[10**4, 2*10**5, 10**5, 10**4]
    for i,cos in enumerate(classes_of_service):
        if (cos == 4):
            dest_mac = ':'.join(f"{random.randint(0, 255):02x}" for _ in range(6))
        else:
            dest_mac = "55:55:55:55:55:0"+str(cos)
        [packets_tmp, count_tmp] = generate_packets(dest_mac, port_rx, cos, max_bytes)   # max_bytes[i]
    
        [packets.append(pkt) for pkt in packets_tmp]
        count += count_tmp

    random.shuffle(packets)

    wrpcap(filename, packets)
    print(f"{count} packets have been written to {filename}")

ports_rx = [1, 2, 3]
classes_of_service = [1, 2, 3, 4]
for port_rx in ports_rx:
    generate_pcap_file(f"input_packets_port_{port_rx}.pcap", port_rx=port_rx, classes_of_service=classes_of_service)
