#!/usr/bin/env python3
# """

# Copyright (c) 2021 Alex Forencich

# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:

# The above copyright notice and this permission notice shall be included in
# all copies or substantial portions of the Software.

# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
# THE SOFTWARE.

# """

import itertools
import logging
import os
import random
import cocotb
import subprocess
from typing import List
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, with_timeout
from cocotbext.axi import AxiStreamBus, AxiLiteMaster, AxiLiteBus, AxiStreamSource, AxiStreamSink
from scapy.all import *
import matplotlib.pyplot as plt
import pandas as pd

SEND_TRAFFIC = True # True or False
num_clock_cycles = 30000 #30000


num_ports = 4   # 4 or 8
num_fifos_per_port = 16

shared_mem_upscale = 2**2

'''
down_s_count = num_ports-1
down_m_count = num_ports-down_s_count
up_s_count = down_m_count
up_m_count = down_s_count
'''
s_count = num_ports
m_count = 1


class TB(object):
    def __init__(self, dut):
        self.dut = dut
        self.log = logging.getLogger("cocotb.tb")
        self.log.setLevel(logging.DEBUG)

        # Start the clock
        cocotb.start_soon(Clock(dut.clk, 4, units="ns").start())  # 250MHz

        # Setup AXI Stream sources and sinks
        self.source = [AxiStreamSource(AxiStreamBus.from_prefix(dut, f"s_axis_port{k+1}"), dut.clk, dut.rst) for k in range(s_count)]
        self.sink = [AxiStreamSink(AxiStreamBus.from_prefix(dut, f"m_axis_port{k+1}"), dut.clk, dut.rst) for k in range(s_count)]

    def set_idle_generator(self, generator=None):
        if generator:
            for source in self.source:
                source.set_pause_generator(generator())

    def set_backpressure_generator(self, generator=None):
        if generator:
            for sink in self.sink:
                sink.set_pause_generator(generator())

    async def reset(self):
        """Asynchronously reset the DUT."""
        self.dut.rst.setimmediatevalue(0)
        await RisingEdge(self.dut.clk)
        await RisingEdge(self.dut.clk)
        self.dut.rst.value = 1
        await RisingEdge(self.dut.clk)
        await RisingEdge(self.dut.clk)
        self.dut.rst.value = 0
        await RisingEdge(self.dut.clk)
        await RisingEdge(self.dut.clk)

global is_first_call
is_first_call = True

def log_signal_change(signal_name, value, time):
    """Log signal changes into a VCD file."""
    global is_first_call
    mode = 'w' if is_first_call else 'a'
    with open("signals.vcd", mode) as f:
        f.write(f"#{time}\n")
        f.write(f"{value} {signal_name}\n")
    is_first_call = False

async def monitor_signal(signal, signal_name, clk):
    """Coroutine to monitor a signal and log its changes."""
    while True:
        await RisingEdge(clk)
        value = signal.value.integer
        time = cocotb.utils.get_sim_time(units='ns')
        log_signal_change(signal_name, value, time)


def generate_graphs(signals_to_monitor):
    """Generate and save a graph of FIFO depths."""
    signal_names = []
    for (name,_) in signals_to_monitor:
        signal_names.append(name)
    
    #signal_names = ["status_depth_fifo0", "status_depth_fifo1", "status_depth_fifo2"]

    plots_directory = "plots"
    if not os.path.exists(plots_directory):
        os.makedirs(plots_directory)
    
    plt.figure(figsize=(20, 12))

    # Define a list of line styles and markers
    line_styles = ['-', '--', '-.', ':']
    markers = ['o', 's', 'D', '^', 'v', 'p', '*']
    colors = plt.cm.tab10.colors  # Use a predefined colormap for distinct colors

    # Iterate over signal names
    for idx, signal_name in enumerate(signal_names):
        times, values = [], []
        current_time = None
        with open("signals.vcd", "r") as f:
            for line in f:
                if line.startswith("#"):
                    current_time = float(line[1:])
                elif line.strip().endswith(signal_name) and current_time is not None:
                    values.append(int(line.split()[0]))
                    times.append(current_time)
                    current_time = None
        
        # Cycle through colors, line styles, and markers for variety
        plt.plot(
            times, values,
            color=colors[idx % len(colors)],                # Cycle through colors
            linestyle=line_styles[idx % len(line_styles)],  # Cycle through line styles
            marker=markers[idx % len(markers)],             # Cycle through markers
            linewidth=1,
            markevery=100,                                   # Space out markers
            label=signal_name
        )

    plt.title("FIFO Fill Level Over Time")
    plt.xlabel("Time (ns)")
    plt.ylabel("FIFO Fill Level (bytes)")
    plt.legend()
    plt.grid(True)
    plt.savefig(f"{plots_directory}/status_depth_evolution.png", dpi=300)

# def generate_graphs(signals_to_monitor):
#     """Generate and save a graph of FIFO depths."""
#     signal_names = []
#     for (name,_) in signals_to_monitor:
#         signal_names.append(name)
    
#     fig, axs = plt.subplots(2, figsize=(18, 10))
    
#     port_list, fifo_list = [], []
#     for signal_name in signal_names:
#         [port, fifo] = extract_numbers(signal_name) # missing function? 
#         port_list.append(port)
#         fifo_list.append(fifo)
        
#     port_list = list(set(port_list))
#     fifo_list = list(set(fifo_list))

#     for port in port_list:
#         cumulative_values = []
#         for fifo in fifo_list:
#             times, values = [], []
#             current_time = None
#             with open("signals.vcd", "r") as f:
#                 for line in f:
#                     if line.startswith("#"):
#                         current_time = float(line[1:])
#                     elif line.strip().endswith(signal_names[len(fifo_list)*int(port)+int(fifo)]) and current_time is not None:
#                         values.append(int(line.split()[0]))
#                         times.append(current_time)
#                         current_time = None
            
#             axs[0].plot(times, values, linestyle='-', label=signal_name)
#             cumulative_values = pad_with_zeros(cumulative_values, len(values)) # missing function? 
#             cumulative_values = [x + y for x, y in zip(cumulative_values, values)]
#         axs[1].plot(times, cumulative_values, linestyle='-', label='status_depth_port_'+port)

#     axs[0].set_title("FIFO Fill Level Over Time")
#     axs[0].set(xlabel="Time (ns)", ylabel="FIFO Fill Level (bytes)")
#     axs[0].legend()
#     axs[0].grid(True)
#     axs[1].set_title("Aggregated Port Fill Level Over Time")
#     axs[1].set(xlabel="Time (ns)", ylabel="Aggregated Port Fill Level (bytes)")
#     axs[1].legend()
#     axs[1].grid(True)
#     fig.savefig("plots/status_depth_evolution.png", dpi=300)

def load_and_convert_pcap(filepath: str) -> List[bytes]:
    """Loads packets from a .pcap file and converts them to raw format."""
    packets = rdpcap(filepath)
    return [raw(packet) for packet in packets]

async def def_tcam_rule(axil_master, dut, base_addr):
    """
    Default TCAM rule for the specified base address.
    """
    log = logging.getLogger("cocotb.tcam_clear")
    log.setLevel(logging.DEBUG)

    status_reg = base_addr + 0x010 
    def_reg = base_addr + 0x004

    log.info(f"Setting default TCAM rules at base address: {hex(base_addr)}")

    while True:
        read_tm_state = await axil_master.read(status_reg, 4)
        value_tm_state = int.from_bytes(read_tm_state.data, byteorder='little')
        log.debug(f"Status register read: {hex(value_tm_state)} at address {hex(status_reg)}")
        await RisingEdge(dut.clk)
        if value_tm_state == 0:
            log.info(f"FIFO ready at base address: {hex(base_addr)}")
            break

    await axil_master.write(def_reg, b'\x01\x00\x00\x00')
    log.debug(f"Clear command written to address {hex(def_reg)}")
    await axil_master.write(def_reg, b'\x00\x00\x00\x00')

async def load_tcam_rules(axil_master, dut, direction, port, rules_df):

    AXIL_PORT_SHIFT = 12
    base_offset = (port << AXIL_PORT_SHIFT) + (direction << (AXIL_PORT_SHIFT-1))

    TCAM_KEY_WDT = 4
    TCAM_DATA_WDT = len(bin(num_fifos_per_port-1))-2

    #TCAM_STATE_READ_OFFSET = 0x10
    TCAM_LINE_LOAD_OFFSET  = 0x10

    log = logging.getLogger("cocotb.tcam_load")
    log.setLevel(logging.DEBUG)

    # Iterate through each row
    for _, row in rules_df.iterrows():
        addr = row['addr']
        data = row['data']
        key = row['key']

        value = key + (data << TCAM_KEY_WDT) + (addr << (TCAM_KEY_WDT+TCAM_DATA_WDT));

        # wait for TCAM manager FSM to be idle
        '''
        while True:
            read_tm_state = await axil_master.read(base_offset + TCAM_STATE_READ_OFFSET, 4)
            value_tm_state = int.from_bytes(read_tm_state.data, byteorder='little')
            await RisingEdge(dut.clk)
            if value_tm_state == 0:
                break
        '''

        data_bytes = int(value).to_bytes(32 // 8, byteorder='little')
        await axil_master.write(base_offset + TCAM_LINE_LOAD_OFFSET, data_bytes)

        # set load_enable
        data_bytes = int(1).to_bytes(32 // 8, byteorder='little')
        await axil_master.write(base_offset + 0x000, data_bytes)
        await RisingEdge(dut.clk)
        #data_bytes = int(0).to_bytes(32 // 8, byteorder='little')
        #await axil_master.write(base_offset + 0x000, data_bytes)
        #await RisingEdge(dut.clk)

        #log.info(f"Rule {i+1} successfully written.")

    # wait for TCAM manager FSM to be idle
    '''
    while True:
        read_tm_state = await axil_master.read(base_offset + TCAM_STATE_READ_OFFSET, 4)
        value_tm_state = int.from_bytes(read_tm_state.data, byteorder='little')
        await RisingEdge(dut.clk)
        if value_tm_state == 0:
            break
    '''

    # set rt_enable
    data_bytes = int(1).to_bytes(32 // 8, byteorder='little')
    await axil_master.write(base_offset + 0x08, data_bytes)
    await RisingEdge(dut.clk)
    #data_bytes = int(0).to_bytes(32 // 8, byteorder='little')
    #await axil_master.write(base_offset + 0x008, data_bytes)
    #await RisingEdge(dut.clk)

    log.info("TCAM rules loading completed.")

async def read_tcam_lookup(axil_master, dut, base_addr, lookup_key):
    """
    Perform some TCAM lookups to check its content
    """

    log = logging.getLogger("cocotb.tcam_lookup")
    log.setLevel(logging.DEBUG)

    TCAM_KEY_WIDTH = 17

    if (len(lookup_key) != TCAM_KEY_WIDTH):
        log.error(f"\t\tError len of lookup_key not accepted")

    log.info(f"Lookup key {lookup_key} from TCAM with base address {hex(base_addr)}")

    # wait for TCAM manager FSM to be idle
    while True:
        read_tm_state = await axil_master.read(base_addr + 0x010, 4)
        value_tm_state = int.from_bytes(read_tm_state.data, byteorder='little')
        await RisingEdge(dut.clk)
        if value_tm_state == 0:
            break

    # add rd en flag
    lookup_key = '1' + lookup_key
    
    # Pad the lookup_key
    if len(lookup_key) % 32 != 0:
        padding = 32 - (len(lookup_key) % 32)
        axil_data = '0' * padding + lookup_key

    try:
        data_bytes = int(axil_data, 2).to_bytes(len(axil_data) // 8, byteorder='little')
    except:
        log.error(f"\t\tError converting axil_data: {e}")

    # write lookup_key
    await axil_master.write(base_addr + 0x200, data_bytes)

    # wait for TCAM manager FSM to be idle
    while True:
        read_tm_state = await axil_master.read(base_addr + 0x010, 4)
        value_tm_state = int.from_bytes(read_tm_state.data, byteorder='little')
        await RisingEdge(dut.clk)
        if value_tm_state == 0:
            break

    axil_data = await axil_master.read(base_addr + 0x200, 4)
    data_int = int.from_bytes(axil_data.data, byteorder='little')

    TCAM_ADDR_WIDTH = 3
    TCAM_DATA_WIDTH = 3
    TCAM_RD_CONTROL = 1 + TCAM_ADDR_WIDTH + TCAM_DATA_WIDTH     # 1 bit to check if result is null

    TCAM_ADDR_WIDTH_VECTOR = (1 << TCAM_ADDR_WIDTH) - 1
    TCAM_DATA_WIDTH_VECTOR = (1 << TCAM_DATA_WIDTH) - 1
    TCAM_RD_CONTROL_VECTOR = (1 << TCAM_RD_CONTROL) - 1

    # Extract and print TCAM output
    vector = data_int & TCAM_RD_CONTROL_VECTOR  # Extract TCAM_RD_CONTROL bits

    # Extract individual fields from the vector
    res_null = (vector >> TCAM_ADDR_WIDTH+TCAM_DATA_WIDTH   ) & 0x1
    res_addr = (vector >> TCAM_DATA_WIDTH                   ) & TCAM_ADDR_WIDTH_VECTOR
    res_data =  vector                                        & TCAM_DATA_WIDTH_VECTOR

    log.info(f"res_null={res_null}, res_addr={res_addr}, res_data={res_data}")
    
    # de-assert rd enable
    axil_word = '0'*(TCAM_KEY_WIDTH+1)
    
    # Pad the lookup_key
    if len(axil_word) % 32 != 0:
        padding = 32 - (len(axil_word) % 32)
        axil_data = '0' * padding + axil_word

    try:
        data_bytes = int(axil_data, 2).to_bytes(len(axil_data) // 8, byteorder='little')
    except:
        log.error(f"\t\tError converting axil_data: {e}")

    # write lookup_key
    await axil_master.write(base_addr + 0x200, data_bytes)

async def read_app_id(axil_master, dut, base_addr):
    """
    Read the APP ID loaded on the FPGA
    """

    log = logging.getLogger("cocotb.app_id_read")
    log.setLevel(logging.DEBUG)

    log.info(f"Reading APP ID from FPGA")

    read_app_id = await axil_master.read(base_addr, 4)
    value_app_id = int.from_bytes(read_app_id.data, byteorder='little')
    await RisingEdge(dut.clk)

    log.info(f"APP ID: {hex(value_app_id)}")

async def load_sched_params(axil_master, dut, direction, params_df):

    FIFO_SEL_WIDTH = len(bin(num_ports*num_fifos_per_port-1))-2
    PARAM_SEL_WIDTH = 3
    PARAM_DATA_WIDTH = 16

    AXIL_PORT_SHIFT = 12
    PARAM_OFFSET = (0x9 << AXIL_PORT_SHIFT) + (direction << (AXIL_PORT_SHIFT-1))

    log = logging.getLogger("cocotb.param_store_load")
    log.setLevel(logging.DEBUG)

    log.info(f"Starting scheduling parameters configuration")

    # Map column names to indices (0 to 5) excluding 'fifo_select'
    param_mapping = {col: (idx-1) for idx, col in enumerate(params_df.columns) if col != 'fifo_select'}

    # Iterate through each row
    for _, row in params_df.iterrows():
        fifo_select = row['fifo_select']

        log.info(f"\tLoading Parameters for FIFO {fifo_select}")
    
        for param, param_index in param_mapping.items():
            # Skip the 'fifo_select' column itself
            if param == 'fifo_select':
                continue

            ### Load parameter ###

            #log.info(f"\t\tLoading parameter: {param}")

            # Format each parameter as a binary string with the specified width
            fifo_select_bin = f"{fifo_select:0{FIFO_SEL_WIDTH}b}"
            param_select_bin = f"{param_index:0{PARAM_SEL_WIDTH}b}"
            param_data_bin = f"{row[param]:0{PARAM_DATA_WIDTH}b}"

            # Concatenate the binary strings
            axil_data = "1" + fifo_select_bin + param_select_bin + param_data_bin

            # Pad the AXIL data
            if len(axil_data) % 32 != 0:
                padding = 32 - (len(axil_data) % 32)
                axil_data = axil_data + '0' * padding
            
            #log.info(f"\t\tAXIL Wr Data: {axil_data}")
            try:
                data_bytes = int(axil_data, 2).to_bytes(32 // 8, byteorder='little')
            except ValueError as e:
                log.error(f"\t\tError converting axil_data: {e}")
                continue

            #reorganized_bytes = bytearray()
            #for j in range(0, len(data_bytes), 4):
            #    chunk = data_bytes[j:j+4]
            #    reorganized_bytes.extend(chunk[::-1])

            await axil_master.write(PARAM_OFFSET, data_bytes)
            data_bytes = int(0).to_bytes(32 // 8, byteorder='little')
            await axil_master.write(PARAM_OFFSET, data_bytes)

            #log.debug(f"\t\taxil_data converted to bytes and reordered: {reorganized_bytes.hex()}")

            #for j in range(0, len(data_bytes), 4):
            #    await axil_master.write(PARAM_OFFSET, reorganized_bytes[j:j+4])

            #log.info(f"\t\tParamater {param} successfully written.")
        
        log.info(f"\tFIFO {fifo_select} successfully configured.")

    # Disable ps write enable
    #log.info(f"\t\tDisabling PS write enable")
    axil_data = "1"

    # Pad the AXIL data
    if len(axil_data) % 32 != 0:
        padding = 32 - (len(axil_data) % 32)
        axil_data = axil_data + '0' * padding

    try:
        data_bytes = int(axil_data, 2).to_bytes(len(axil_data) // 8, byteorder='little')
    except:
        log.error(f"\t\tError converting axil_data: {e}")

    #await axil_master.write(PARAM_OFFSET, data_bytes)

    log.info(f"Paramater setting completed.")


async def read_mrecn_status(axil_master, dut, base_addr):
    """
    Read the status of the MRECN registers
    """
    log = logging.getLogger("cocotb.mrecn_read")
    log.setLevel(logging.DEBUG)

    log.info(f"Reading the status of the MRECN registers")

    PORT_COUNT_RX_DOWN = 7
    N_FIFO_PER_PORT = 2**2
    NUM_FIFO = PORT_COUNT_RX_DOWN * N_FIFO_PER_PORT

    MRECN_WIDTH = 6
    MRECN_REPORTS_PER_TRANSACTION = 32//MRECN_WIDTH
    TOTAL_AXIL_MRECN_TRANSACTIONS = NUM_FIFO//MRECN_REPORTS_PER_TRANSACTION +1

    for i in range(TOTAL_AXIL_MRECN_TRANSACTIONS):
        axil_data = await axil_master.read(base_addr + i*0x4, 4)
        data_int = int.from_bytes(axil_data.data, byteorder='little')

        # Extract and print each report
        for j in range(MRECN_REPORTS_PER_TRANSACTION): 
            # Exit when we pass NUM_FIFO
            if (i*MRECN_REPORTS_PER_TRANSACTION+j >= NUM_FIFO):
                break

            # Compute the bit positions for the current vector
            start_bit = j * MRECN_WIDTH
            vector = (data_int >> start_bit) & 0x3F  # Extract 6 bits

            # Extract individual fields from the vector
            mrce = (vector >> 5) & 0x1                 # MSB (1 bit)
            mrecn_res_id = (vector >> 3) & 0x3         # Next 2 bits
            mrecn_cong_sev = vector & 0x7             # LSB (3 bits)

            log.info(f"FIFO {i*MRECN_REPORTS_PER_TRANSACTION+j}: MRCE={mrce}, mrecn_res_id={mrecn_res_id}, mrecn_cong_sev={mrecn_cong_sev}")



def gen_depth_list_0(num_ports, num_fifos_per_port, dut):
    depth_list = []
    for i in range(num_ports):
        for j in range(num_fifos_per_port):
            depth_list.append( ("status_depth_port_"+str(i)+"_fifo_"+str(j),
                                 dut.mqnic_app_block_scheduler_inst.app_switch.app_top_inst.direction_0.top_scheduler_0.top_traffic_manager_inst.STATIC_FIFO.
                                 gen_demux[i].gen_fifo[j].fifo_inst.status_depth) )
    return depth_list

def gen_depth_list_1(num_ports, num_fifos_per_port, dut):
    depth_list = []
    for i in range(num_ports):
        for j in range(num_fifos_per_port):
            depth_list.append( ("status_depth_port_"+str(i)+"_fifo_"+str(j),
                                 dut.mqnic_app_block_scheduler_inst.app_switch.app_top_inst.direction_1.top_scheduler_1.top_traffic_manager_inst.STATIC_FIFO.
                                 gen_demux[i].gen_fifo[j].fifo_inst.status_depth) )
    return depth_list

def gen_depth_list_shared_mem(num_ports, num_fifos_per_port,shared_mem_upscale, dut):
    depth_list = []
    NUM_FIFO = num_fifos_per_port*shared_mem_upscale
    for i in range(num_ports):
        for j in range(NUM_FIFO):
            depth_list.append( ("status_depth_port_"+str(i)+"_fifo_"+str(j),
                                dut.mqnic_app_block_scheduler_inst.top_scheduler_down_inst.top_traffic_manager_inst.SHARED_MEM_FIFO.
                                gen_shared_memory_fifo[i].shared_memory_fifo_inst.gen_fifo[j].fifo_inst.status_depth) )
    return depth_list

num_rules = num_fifos_per_port
rules = {
    'addr'  : [i for i in range(num_rules)],
    'data'  : [i%2 for i in range(num_rules)],
    'key'   : [i for i in range(num_rules)]
}
tcam_rules_df = pd.DataFrame(data=rules)

num_fifo = num_ports*num_fifos_per_port
params = {
    'fifo_select'       : [i for i in range(num_fifo)],
    #'priority'          : [1 for i in range(num_fifo)],
    'priority'          : [1 if i < num_fifo/2 else 2 for i in range(num_fifo)],
    'shaping_en'        : [0 for i in range(num_fifo)],
    #'shaping_en'        : [1 if i%4==0 else 0 for i in range(num_fifo)],
    'shaping_max_rate'  : [80 for i in range(num_fifo)],
    'drr_quantum'       : [3000 for i in range(num_fifo)],
    #'drr_quantum': [10000 if i < num_fifo/2 else 500 for i in range(num_fifo)],
    'starvation_timeout': [10000 for i in range(num_fifo)],
    'mrecn_field': [int(0b110101) if i%4==0 else 0 for i in range(num_fifo)],
}
params_df = pd.DataFrame(data=params)


@cocotb.test()
async def run_test(dut):
    tb = TB(dut)
    axil_master = AxiLiteMaster(AxiLiteBus.from_prefix(dut, "s_axil_app_ctrl"), dut.clk, dut.rst)
    await tb.reset()
    for _ in range(10):
        await RisingEdge(dut.clk)

    await read_app_id(axil_master, dut, 0x0000)

    for i in range(num_ports):
        await load_tcam_rules(axil_master, dut, 0, i+1, tcam_rules_df)
        await load_tcam_rules(axil_master, dut, 1, i+1, tcam_rules_df)

    await load_sched_params(axil_master, dut, 0, params_df)
    await load_sched_params(axil_master, dut, 1, params_df)
    '''
    await load_sched_params(axil_master, dut, 0x9000, "scheduling_parameters/sched_params.csv")
    
    await def_tcam_rule(axil_master, dut, 0x1000)
    
    await load_tcam_rules_from_mem(axil_master, dut, 0x1000, "simulation_rules/dispatch_rule_up.mem")
    
    await load_tcam_rules_from_mem(axil_master, dut, 0x2000, "simulation_rules/dispatch_rule_down.mem")
    await load_tcam_rules_from_mem(axil_master, dut, 0x3000, "simulation_rules/dispatch_rule_down.mem")
    await load_tcam_rules_from_mem(axil_master, dut, 0x4000, "simulation_rules/dispatch_rule_down.mem")
    await load_tcam_rules_from_mem(axil_master, dut, 0x5000, "simulation_rules/dispatch_rule_down.mem")
    await load_tcam_rules_from_mem(axil_master, dut, 0x6000, "simulation_rules/dispatch_rule_down.mem")
    await load_tcam_rules_from_mem(axil_master, dut, 0x7000, "simulation_rules/dispatch_rule_down.mem")
    await load_tcam_rules_from_mem(axil_master, dut, 0x8000, "simulation_rules/dispatch_rule_down.mem")

    await read_tcam_lookup(axil_master, dut, 0x2000, '10000000001100100')
    await read_tcam_lookup(axil_master, dut, 0x2000, '00000000001100100')
    await read_tcam_lookup(axil_master, dut, 0x2000, '11010000011001000')
    await read_tcam_lookup(axil_master, dut, 0x2000, '11010000011001001')
    '''
    ########################

    if (SEND_TRAFFIC):
        # Generate the list of signals to monitor
        signals_to_monitor = gen_depth_list_0(s_count, num_fifos_per_port, dut)
        #signals_to_monitor = gen_depth_list_shared_mem(1, num_fifos_per_port,shared_mem_upscale, dut)
        #signals_to_monitor = []

        # Start monitoring signals
        for name, signal in signals_to_monitor:
            cocotb.start_soon(monitor_signal(signal, name, dut.clk))

        # Load and convert PCAP files for each port
        filepaths = [f'set_packets/input_packets_port_{i + 1}.pcap' for i in range(s_count)]
        rx_data_sets = [load_and_convert_pcap(filepath) for filepath in filepaths]

        # Send data to the sources
        pkts_sent = 0
        for port_idx, data_set in enumerate(rx_data_sets):
            for packet in data_set:
                pkts_sent += 1
                await tb.source[port_idx].send(packet)
            #break                                           # break is used to send traffic only on the first port

        received_packets = []

        for _ in range(num_clock_cycles):
            try:
                packet = await with_timeout(tb.sink[0].recv(), 1, 'ns')
                if packet:
                    received_packets.append(bytes(packet.tdata))
            except cocotb.result.SimTimeoutError:
                pass             
            await RisingEdge(dut.clk)

        if received_packets:
            scapy_packets = [Ether(pkt) for pkt in received_packets if pkt is not None]
            wrpcap("output_TX0.pcap", scapy_packets)
            tb.log.info(f"{len(scapy_packets)}/{pkts_sent} packets written to output_TX0.pcap")
        else:
            tb.log.warning("No packets received. Generating empty output_TX0.pcap")
            wrpcap("output_TX0.pcap", [])


        generate_graphs(signals_to_monitor)

        #await read_mrecn_status(axil_master, dut, 0x9000)    
