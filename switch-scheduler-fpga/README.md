# MRECN-Switch-Scheduler-FPGA
RTL implementation of a switch featuring a programmable packet scheduler, supporting the MRECN module to dynamically adapt per-slice bandwidth allocation based on multi-resource congestion.


---

## Repository Structure

```
.
├── c_driver/      # C++ driver and configuration files
├── hw_test/       # Hardware testing and validation scripts
├── src/           # RTL source code and simulation
│   ├── rtl/       # Verilog HDL modules
│   ├── tb/        # Testbench and simulation wrappers
│   ├── lib/       # Shared RTL libraries
├── LICENSE
└── README.md
```

---

## `c_driver/`

Contains the C++ driver used to configure and control the scheduler, intended to be used when the module is integrated within the [Corundum NIC](https://github.com/corundum/corundum) design.

---

## `hw_test/`

Provides tools and scripts for validating the design on real hardware. Intended to be used when the module is integrated within the [Corundum NIC](https://github.com/corundum/corundum) design.

---

## `src/rtl/`

RTL implementation of the packet processing and scheduling logic.

### `sched_switch_app/`

Main application logic.

Top-level modules:

* `app_top.v` — top module featuring two versions: Switch or NIC
* `top_scheduler.v` — scheduler module instantiated by app_top.v
* `mqnic_app_block_sched.v` — wrapper to be used when integrating the module as Corundum App block

### `packet_processing/`

Implements packet parsing and dispatch:

* Packet header parsing
* TCAM-based classification
* Dispatcher based on a FSM

### `packet_scheduling/`

Implements traffic scheduling:

* FIFO buffers
* Push-In Extract-Out (PIEO) scheduler
* Per-FIFO programmable scheduling parameters
* Per-FIFO statistics
* MR-ECN module to dynamically adapt parameters based on congestion

---

## `src/tb/`

Simulation environment for the application. Includes:

* Verilog simulation wrapper
* Python files for packet generation and cocotb simulation
* Scheduler configuration files
* 
---

## Requirements

Same as Corundum NIC, see the [documentation](https://docs.corundum.io/en/latest/).


## License

See the `LICENSE` file for license information.
