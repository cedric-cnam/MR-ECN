# Description

The implemented toolchain is designed to automate the process of simulating hardware designs. Its primary use is to send packet collections to the design under test and allows for the analysis of internal signals and scheduled packets. Les outils utilisé

![Simulation Toolchain](<../../media/Simulation toolchain.drawio.png>)

## Contents of this directory:

1. A Python script for test automation.
2. A Makefile for using cocotb and integrating sources.
3. Un fichier contenant les outils pour créer les règles à charger dans le tcam.
4. A folder containing packet collections.
5. A packet collection generator.

## Required system packages:

- Python 3 (python or python3, depending on distribution)
- Icarus Verilog (iverilog)
- GTKWave (gtkwave)

## Required Python packages:

- cocotb
- cocotb-bus
- cocotb-test
- cocotbext-axi
- cocotbext-eth
- cocotbext-pcie
- pytest
- scapy

## Usage

### Generating Rules (.mem)

There are two ways to configure the TCAM: the first is to load a `.mem` file during the build process, and the second is at runtime via PCIe/AXIS. The simulation supports both methods.

The first step is to build the `.mem` files corresponding to the rules you want to use. To do this, fill in the `.csv` file with the desired rules (refer to the project’s README for details) and execute the `tcam_csv_to_binary_builder.py` script, specifying the `.csv` file as follows:

### Création des collection de paquet (.pcap)

You can use the Python script `packet_collection_generator.py` as needed to generate packet collections. The default operation generates three packet collections corresponding to the three RX ports. The generated packets are of random size and content, except for the src Mac and Dest Mac addresses. The value of Mac Dest is processed in our DUT and affects FIFO allocation and whether the packet is dropped.

- "55:55:55:55:55:03": 25, # High fifo priority
- "55:55:55:55:55:02": 25, # Medium fifo priority
- "55:55:55:55:55:01": 25, # Low fifo priority
- "random": 25 # Drop packets

The src Mac value indicates the port number (most significant byte) and the sending order on this port (least significant bytes).

Once the packets are generated, they can be sent to the inputs of the design under test wrapper by modifying the paths in `test_wrapper_sim_only.py`:

- filepath_rx1 = 'set_packets/input_packets_port1.pcap'
- filepath_rx2 = 'set_packets/input_packets_port2.pcap'
- filepath_rx3 = 'set_packets/input_packets_port3.pcap'

To start the simulation, run the Makefile with the command `make` to generate an output pcap and the corresponding .vcd files for the internal signals. By default, the "status_depth" signals of the FIFOs are monitored and graphed in `status_depth_evolution.png`.

### Using the Test Bench

You can now execute the test bench with a simple make command. This will test your module with the default rules. If you want to perform runtime simulation, you will need to use the following functions:

    clear_tcam_rule: Clears all existing rules from the TCAM.
    launch_default_tcam_rules: Restores the default rules to the TCAM.
    load_tcam_rules_from_mem: Loads a set of rules from a .mem file.

Here are some examples of how these functions are used in the code:

```python
await clear_tcam_rule(axil_master, dut, 0x1000)
```

In this case, the TCAM corresponding to RX Port 1 is cleared.

```python
await launch_default_tcam_rules(axil_master, dut, 0x2000)
```

This restores the default rules to the TCAM of RX Port 2.

```python
await load_tcam_rules_from_mem(axil_master, dut, 0x3000, "rt_rule.sim_0.mem")
```

Here, rt_rule.sim_0.mem is loaded into the TCAM of RX Port 3.

### output

The script automatically generates a monitoring report of the FIFO prioritization fill rates, which is displayed as a graph. Additionally, an output file output_TX0.pcap is generated, containing all packets exiting through this port.