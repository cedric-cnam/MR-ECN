from scapy.all import Ether, Dot1Q, IP, wrpcap
import random

def generate_mac_sequence(total_packets, port_rx):
    """Génère une séquence d'adresses MAC source en incorporant le numéro de port RX."""
    port_hex = f"{port_rx:02x}"
    return [f"{port_hex}:00:00:00:{i//256:02x}:{i%256:02x}" for i in range(total_packets)]

def create_packet(dest_mac, src_mac, eth_type, tci_priority, vlan_id, incorrect_eth_type=False):
    """Crée un paquet Ethernet avec des champs Ethertype et VLAN TCI variables."""
    # Si incorrect_eth_type est True, définissons un EtherType incorrect aléatoire
    eth_type = eth_type if not incorrect_eth_type else random.choice([0x0807, 0x0805, 0x86DD])
    
    """Different size distributions for different classes of service"""
    if (tci_priority >= 0 or tci_priority < 2):
        payload_size = random.randint(60, 150)
    elif (tci_priority >= 2 or tci_priority < 4):
        payload_size = random.randint(100, 500)
    elif (tci_priority >= 4 or tci_priority < 6):
        payload_size = random.randint(150, 1000)
    else:
        payload_size = 20
    
    # Taille aléatoire du payload
    payload_size = random.randint(60, 1000)
    payload = bytes(random.getrandbits(8) for _ in range(payload_size))
    
    # Création du paquet Ethernet avec Dot1Q (pour le VLAN)
    packet = Ether(dst=dest_mac, src=src_mac, type=eth_type) / Dot1Q(prio=tci_priority, vlan=vlan_id) / IP(dst="192.168.1.2") / payload
    return packet

def generate_pcap_file(filename, total_packets=3*20, distribution=None, port_rx=1):
    """Génère un fichier PCAP contenant des paquets avec des destinations, tailles, et TCI variables."""
    if distribution is None:
        distribution = {
            "55:55:55:55:55:03": int(total_packets/3),  # High priority VLAN
            "55:55:55:55:55:02": int(total_packets/3),  # Medium priority VLAN
            "55:55:55:55:55:01": int(total_packets/3),  # Low priority VLAN
        }

    eth_type_correct = 0x8100  
    eth_type_incorrect_ratio = 0.3  # 10% des paquets auront un mauvais EtherType

    dest_macs = []
    for dest_mac, count in distribution.items():
        for _ in range(count):
            if dest_mac == "random":
                dest_mac = ':'.join(f"{random.randint(0, 255):02x}" for _ in range(6))
            dest_macs.append(dest_mac)

    random.shuffle(dest_macs)

    # Génération des adresses MAC source
    src_macs = generate_mac_sequence(total_packets, port_rx)

    # Création des paquets avec des priorités TCI aléatoires
    packets = []
    for i in range(total_packets):
        dest_mac = dest_macs[i]
        src_mac = src_macs[i]
        
        # Génération des paramètres du VLAN TCI
        if (dest_mac == "55:55:55:55:55:03"):
            tci_priority = 1
        elif (dest_mac == "55:55:55:55:55:02"):
            tci_priority = 3
        elif (dest_mac == "55:55:55:55:55:01"):
            tci_priority = 5
        else:
            tci_priority = 7
            
        vlan_id = random.randint(1, 4094)    # 12 bits pour le VLAN ID (1-4094)

        # Décider si ce paquet aura un EtherType incorrect
        incorrect_eth_type = random.random() < eth_type_incorrect_ratio
        
        # Créer le paquet avec les paramètres déterminés
        packet = create_packet(dest_mac, src_mac, eth_type_correct, tci_priority, vlan_id, incorrect_eth_type)
        packets.append(packet)

    # Sauvegarder les paquets dans le fichier PCAP
    wrpcap(filename, packets)
    print(f"{total_packets} packets have been written to {filename}")

# Génération des fichiers PCAP pour différents ports RX
ports_rx = [1, 2, 3]
for port_rx in ports_rx:
    generate_pcap_file(f"input_packets_port_{port_rx}.pcap", port_rx=port_rx)
