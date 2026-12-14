import csv
import os

def calculate_width(value):
    """Calcule la largeur minimale en bits pour représenter une valeur binaire."""
    return len(f"{value:b}")

def field_to_binary(field, width):
    """Convertit un champ en binaire avec une largeur fixe, remplaçant 'z' par '0'."""
    if 'z' in field:
        # Remplace chaque "z" par '0' pour ignorer les bits masqués
        bin_value = ''.join('0' if char == 'z' else char for char in field[2:])  # Ignore '0x'
        return f"{bin_value:0>{width}}"  # Largeur fixe
    else:
        # Conversion normale en binaire
        value = int(field, 2)
        return f"{value:0{width}b}"

def field_to_mask(field, width):
    """Génère un masque binaire basé sur 'z', où 'z' devient '1' et les autres '0'."""
    if 'z' in field:
        # Remplace chaque "z" par '1' (masqué), sinon '0'
        mask = ''.join('1' if char == 'z' else '0' for char in field[2:])
        return f"{mask:0>{width}}"  # Largeur fixe
    else:
        # Pas de 'z', donc tout est '0'
        return '0' * width

def generate_mem_file(csv_filename):
    max_address_value = 0
    max_data_value = 0
    
    # Première passe pour calculer les largeurs maximales des adresses et des données
    with open(csv_filename, newline='') as csvfile:
        reader = csv.DictReader(csvfile)
        for row in reader:
            address = int(row['address'], 2)
            data = int(row['data'], 2)
            max_address_value = max(max_address_value, address)
            max_data_value = max(max_data_value, data)

    # Calcul des largeurs d'adresse et de données
    TCAM_ADDR_WIDTH = 3 #calculate_width(max_address_value)
    TCAM_DATA_WIDTH = 3 #calculate_width(max_data_value)
    
    # Largeurs fixes pour la clé TCAM et le masque
    TCAM_KEY_WIDTH = 17  # 17 bits pour la clé TCAM
    TCAM_MASK_WIDTH = 17  # 17 bits pour le masque

    # Nom du fichier de sortie
    output_filename = os.path.splitext(csv_filename)[0] + '.mem'

    # Ouverture du fichier CSV et création du fichier .mem
    with open(csv_filename, newline='') as csvfile:
        reader = csv.DictReader(csvfile)

        with open(output_filename, 'w') as memfile:
            for row in reader:
                # Extraction des champs
                address = row['address'].strip()
                data = row['data'].strip()
                tpid_validity = row['tpid_validity'].strip()
                priority = row['priority'].strip()
                dei = row['DEI'].strip()
                vlan_id = row['VLAN_ID'].strip()

                # Conversion de l'adresse et des données en binaire
                address_bin = f"{int(address, 2):0{TCAM_ADDR_WIDTH}b}"
                data_bin = f"{int(data, 2):0{TCAM_DATA_WIDTH}b}"

                # Conversion des champs en binaire (clé TCAM)
                tpid_validity_bin = field_to_binary(tpid_validity, 1)  # 1 bit pour tpid_validity
                priority_bin = field_to_binary(priority, 3)  # 3 bits pour priority
                dei_bin = field_to_binary(dei, 1)  # 1 bit pour dei
                vlan_id_bin = field_to_binary(vlan_id, 12)  # 8 bits pour vlan_id

                # Génération de la clé TCAM
                key_bin = tpid_validity_bin + priority_bin + dei_bin + vlan_id_bin
                key_bin = key_bin.zfill(TCAM_KEY_WIDTH)  # Remplir à gauche pour atteindre 17 bits

                # Génération du masque TCAM
                tpid_validity_mask = field_to_mask(tpid_validity, 1)
                priority_mask = field_to_mask(priority, 3)
                dei_mask = field_to_mask(dei, 1)
                vlan_id_mask = field_to_mask(vlan_id, 12)
                mask_bin = tpid_validity_mask + priority_mask + dei_mask + vlan_id_mask

                # Écriture dans le fichier .mem : adresse, données, clé TCAM, masque
                memfile.write(f"{address_bin}{data_bin}{key_bin}{mask_bin}\n")

    print(f"Memory file generated: {output_filename}")

if __name__ == "__main__":
    # Appel du script avec un fichier CSV en argument
    import argparse
    parser = argparse.ArgumentParser(description='Generate .mem file from .csv')
    parser.add_argument('csv_filename', type=str, help='The CSV file to process')
    args = parser.parse_args()
    generate_mem_file(args.csv_filename)
