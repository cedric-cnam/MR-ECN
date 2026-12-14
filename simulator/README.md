# MR-ECN Simulator

This repository contains the discrete-event simulator and experiment scripts used to evaluate **Multi-Resource Explicit Congestion Notification (MR-ECN)** in a multi-slice, multi-domain resource allocation scenario.

The simulator compares MR-ECN-based local resource allocation adjustments with centralized resource reallocation in response to changes in resource availability. It evaluates their effects on resource waste and slice Quality of Service (QoS), considering different allocation policies, notification delays, centralized computation times, and resource shock durations.

## Model overview

The simulated infrastructure comprises three resource domains:

- **Radio:** resource blocks (RB).
- **Network:** bandwidth (BW).
- **Computing:** virtual CPUs (vCPU).

Multiple slices share the available resources across these domains. Each slice has a demand in every domain, and resource availability can change over time due to resource shocks.

A resource shock affects a specific slice and resource domain. It is characterized by:
- Start and end times.
- The affected slice.
- The affected resource domain.
- The fraction of the resource allocation that remains available during the shock.

The simulator supports overlapping shocks and tracks their effects on resource availability and slice service.

### Centralized reallocation and MR-ECN

The centralized strategy reacts to resource availability changes after a delay of

$$
D_{\mathrm{central}} = 2\tau + \delta
$$

where \(\tau\) represents the notification delay and \(\delta\) the centralized allocation computation time.

MR-ECN applies a temporary local allocation adjustment after a delay of \(\tau\). The adjustment remains active until the corresponding recovery notification takes effect or a regular centralized reallocation is applied.

The simulator supports two allocation policies:

- **Max-Min:** Max-Min fair resource allocation.
- **Mood:** Mood-based resource allocation.

## Repository structure

```text
.
├── experiments/
│   ├── analyze_experiments.py
│   ├── generators.py
│   ├── gen_plots.py
│   ├── metrics.py
│   ├── run_experiments.py
│   ├── run_simulation.py
│   └── scenarios.py
├── models/
│   ├── allocation.py
│   ├── allocation_factory.py
│   ├── config.py
│   ├── mitigation.py
│   ├── mitigation_factory.py
│   ├── strategy.py
│   └── strategy_factory.py
├── simulator/
│   ├── engine.py
│   ├── events.py
│   ├── formatters.py
│   └── mitigation_manager.py
└── results/
    ├── analysis/
    ├── plots/
    └── raw/
```

- `simulator/`: discrete-event simulation engine and event/mitigation handling.
- `models/`: resource, slice, allocation, strategy, and mitigation models.
- `experiments/`: scenario definitions, random instance generation, experiment execution, metric calculation, analysis, and plotting.
- `results/raw/`: raw experiment results.
- `results/analysis/`: aggregated experiment summaries.
- `results/plots/`: generated figures.

## Installation

The simulator requires Python and the following third-party packages: NumPy, pandas, and Matplotlib.

Install the dependencies from the repository root using:

```bash
python -m pip install -r requirements.txt
```

No additional installation of the simulator is required. Once the dependencies are installed, the scripts can be run directly from the repository root.

## Running the simulator

The simulator can be run directly from the repository root:

```bash
python -m experiments.run_simulation baseline
```

Available scenarios are:

| Scenario | Description |
|---|---|
| `baseline` | Two resource shocks affecting different slices |
| `no-shocks` | No resource availability changes |
| `full-outage` | Complete loss of one resource for a slice |
| `overlapping-shocks` | Overlapping shocks affecting the same slice and domain |
| `congested` | Initially congested infrastructure with multiple shocks |
| `short-shock` | Short-duration resource shock |
| `edge-case` | Event-ordering and boundary-condition scenario |

For example, to run the baseline scenario with MR-ECN enabled:

```bash
python -m experiments.run_simulation baseline --mitigation mrecn
```

The allocation policy, strategy, simulation duration, and MR-ECN activation delay can also be configured through command-line arguments. Use:

```bash
python -m experiments.run_simulation --help
```

to see the available options.

## Reproducing the experiments

The main experiment script generates random simulation instances and evaluates both allocation policies, with and without MR-ECN.

For each generated instance, the same slice demands, resource capacities, and resource shocks are reused across the evaluated configurations. This enables paired comparisons between the centralized baseline and MR-ECN.

The default experiment configuration uses:

| Parameter | Default values |
|---|---|
| Number of instances | 300 |
| Random seed (first instance) | 42 |
| Simulation horizon | 50 time units |
| Notification delay \(\tau\) | 0, 1, 2, 4 |
| Centralized computation time \(\delta\) | 0, 2, 4, 8 |
| Mean shock duration | 4, 8, 12, 16 |
| Allocation policies | Max-Min, Mood |
| Mitigation strategies | Centralized baseline, MR-ECN |

The default configuration evaluates 76,800 simulation runs.

To execute the complete experiment:

```bash
python -m experiments.run_experiments
```

The output is written to:

```text
results/raw/combined_sensitivity.csv
```

The experiment parameters can be changed through command-line arguments. For example:

```bash
python -m experiments.run_experiments \
    --num-instances 10 \
    --seed 42 \
    --tau-values 1 2 \
    --delta-values 2 4 \
    --mean-shock-durations 4 8 \
    --output results/raw/test_experiment.csv
```

## Analyzing and plotting results

After running the experiments, aggregate the results using:

```bash
python -m experiments.analyze_experiments
```

By default, this reads `results/raw/combined_sensitivity.csv` and writes the aggregated results to:

```text
results/analysis/combined_sensitivity_summary.csv
```

Generate the plots using:

```bash
python -m experiments.gen_plots
```

The figures are saved in:

```text
results/plots/
```

The analysis considers the following metrics:

- **Mean QoS:** average resource-based service ratio across slices and the simulation horizon.
- **Maximum QoS loss:** maximum QoS degradation observed for each slice.
- **Mean normalized resource waste:** resource waste normalized by the initial capacity and simulation horizon, averaged across resource domains.

Positive waste reduction indicates that MR-ECN reduces resource waste relative to centralized reallocation.

The repository includes the raw results, aggregated summaries, and generated plots used in the paper. These artifacts can be inspected without rerunning the experiments.

## Reproducibility

Random experiment instances are generated using explicit seeds. The seed of each instance is recorded in the raw results, together with the allocation policy, mitigation strategy, notification delay, computation time, and mean shock duration.

The simulator uses abstract time units. The parameters \(\tau\), \(\delta\), and shock durations are intended to represent configurable timescales rather than a specific deployment.

The simulation is a system-level abstraction of cross-domain resource allocation. It does not model packet-level forwarding or detailed notification propagation across individual network elements.

## Reference

This software accompanies the research paper:

*Multi-Resource Explicit Congestion Notification*, by Mario Patetta, Stefano Secci, and Sami Taktak, submitted to the *IEEE/ACM Transactions on Networking (ToN)*.

The preprint is available on [HAL](https://hal.science/hal-05668213).