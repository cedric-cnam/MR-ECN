#!/bin/bash

set -euo pipefail

# Set working directories
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CORUNDUM_DRIVER_DIR="$SCRIPT_DIR/../../corundum/modules/mqnic"
HEIDIS_DRIVER_DIR="$SCRIPT_DIR/../../c_driver"

### MQNIC SETUP
# Ensure the directory exists
if [[ ! -d "$CORUNDUM_DRIVER_DIR" ]]; then
    echo "[X] Error: Directory $CORUNDUM_DRIVER_DIR does not exist."
    exit 1
fi

# Change to the working directory
cd "$CORUNDUM_DRIVER_DIR"
echo "[*] Changed to working directory: $CORUNDUM_DRIVER_DIR"

# Check if module is already loaded
if ! grep -qw "^mqnic" /proc/modules; then
    echo "Loading module: mqnic"
    insmod mqnic.ko
else
    echo "Module mqnic is already loaded."
fi

### ETHTOOL SETUP
#ethtool -G eth6 rx 32768
#for i in {2..9}; do 
#  ip link set dev eth$i up;
#done

### AXIL SETUP
# Ensure the directory exists
if [[ ! -d "$HEIDIS_DRIVER_DIR" ]]; then
    echo "[x] Error: Directory $HEIDIS_DRIVER_DIR does not exist."
    exit 1
fi

# Change to the working directory
cd "$HEIDIS_DRIVER_DIR"
echo "[*] Changed to working directory: $HEIDIS_DRIVER_DIR"

make clean
make

NUM_PORTS=4

### Get NUM_VLANS
# Get TCAM_DATA_WIDTH
TCAM_DATA_WIDTH=$(sudo ./heidis -a | awk '/TCAM_DATA_WIDTH:/ { print $2 }')

# Check that a value was extracted
if [[ -z "$TCAM_DATA_WIDTH" ]]; then
    echo "Error: Failed to extract TCAM_DATA_WIDTH"
    exit 1
fi

# Compute NUM_VLANS = 1 << TCAM_DATA_WIDTH
NUM_VLANS=$(echo "2^$TCAM_DATA_WIDTH" | bc)

### reset app block
echo "[*] Resetting application block"
sudo ./heidis -r

### port 1 setup
echo "[*] Port 1 setup"

sudo ./heidis -c "0:1"

sudo ./heidis -l "0:1:0:4:0"
sudo ./heidis -l "0:1:1:5:1"
sudo ./heidis -l "0:1:2:6:2"
sudo ./heidis -l "0:1:3:7:3"
sudo ./heidis -l "0:1:4:8:4"
sudo ./heidis -l "0:1:5:9:5"
sudo ./heidis -l "0:1:6:10:6"
sudo ./heidis -l "0:1:7:11:7"
sudo ./heidis -l "0:1:8:12:8"
sudo ./heidis -l "0:1:9:13:9"
sudo ./heidis -l "0:1:10:14:10"
sudo ./heidis -l "0:1:11:15:11"

sudo ./heidis -T "0:1"


### port 2 setup
echo "[*] Port 2 setup"

sudo ./heidis -c "0:2"

sudo ./heidis -l "0:2:0:0:0"
sudo ./heidis -l "0:2:1:1:1"
sudo ./heidis -l "0:2:2:2:2"
sudo ./heidis -l "0:2:3:3:3"

sudo ./heidis -T "0:2"

### port 3 setup
echo "[*] Port 3 setup"

sudo ./heidis -c "0:3"

sudo ./heidis -l "0:3:0:0:4"
sudo ./heidis -l "0:3:1:1:5"
sudo ./heidis -l "0:3:2:2:6"
sudo ./heidis -l "0:3:3:3:7"

sudo ./heidis -T "0:3"

### port 4 setup
echo "[*] Port 4 Setup"

sudo ./heidis -c "0:4"

sudo ./heidis -l "0:4:0:0:8"
sudo ./heidis -l "0:4:1:1:9"
sudo ./heidis -l "0:4:2:2:10"
sudo ./heidis -l "0:4:3:3:11"

sudo ./heidis -T "0:4"

### scheduling parameter setup
sleep 1

echo "[*] Scheduling parameters setup"

NUM_FIFOS=$((NUM_VLANS * NUM_PORTS))

for (( i=0; i<NUM_FIFOS; i++ )); do
  sudo ./heidis -P "0:$i:0:6"
  sudo ./heidis -P "0:$i:1:1"
  sudo ./heidis -P "0:$i:2:20"
  sudo ./heidis -P "0:$i:3:10000"
done

sleep 1

echo "[*] Reset pkt counters"

sudo ./heidis -N
