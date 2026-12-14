# MR-ECN

**Multi-Resource Explicit Congestion Notification (MR-ECN)** is a data-plane signaling mechanism that enables resource-specific congestion notification and local resource allocation adjustments in network slicing environments.

This repository contains two complementary components developed to design, implement, and evaluate MR-ECN.

## Repository components

### FPGA-based switch scheduler

The `switch-scheduler-fpga/` directory contains the Verilog implementation of the programmable packet scheduler supporting MR-ECN, together with the software and tools used for FPGA configuration and hardware evaluation.

See the [FPGA scheduler README](switch-scheduler-fpga/README.md) for implementation details and instructions.

### System-level simulator

The `simulator/` directory contains a discrete-event simulator used to evaluate MR-ECN in multi-slice, multi-domain resource allocation scenarios involving radio, network, and computing resources.

See the [simulator README](simulator/README.md) for installation instructions, configuration, and experiment execution.

## Reference

If you use this repository in academic work, please cite the corresponding paper:

*Multi-Resource Explicit Congestion Notification*, by Mario Patetta, Stefano Secci, and Sami Taktak, submitted to the *IEEE/ACM Transactions on Networking*.

The preprint is available on [HAL](https://hal.science/hal-05668213).

