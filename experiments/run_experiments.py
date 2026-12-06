
import argparse
import csv
import copy
import math
from pathlib import Path

from experiments.generators import (
    ExperimentConfig,
    generate_random_instance,
)
from experiments.metrics import calculate_metrics
from models.strategy_factory import build_strategy
from models.mitigation_factory import build_mitigation_policy
from simulator.engine import Simulator


POLICIES = ("max_min", "mood")
MITIGATIONS = ("none", "mrecn")
DOMAINS = ("radio", "network", "compute")


def run_one_configuration(
    slices,
    resources,
    shocks,
    args,
    policy_name,
    mitigation_name,
    tau,
    delta,
):
    """Run one policy/mitigation combination on an isolated instance."""

    strategy = build_strategy(
        tau=tau,
        delta=delta,
        allocation_policy=policy_name,
    )

    mitigation_kwargs = (
        {"tau_e": tau}
        if mitigation_name == "mrecn"
        else {}
    )
    mitigation = build_mitigation_policy(
        mitigation_name,
        **mitigation_kwargs,
    )

    simulator = Simulator(
        slices=copy.deepcopy(slices),
        resources=copy.deepcopy(resources),
        shocks=copy.deepcopy(shocks),
        strategy=strategy,
        mitigation=mitigation,
        end_time=args.end_time,
    )

    results = simulator.run()

    return calculate_metrics(
        results,
        resources.availability,
        len(slices),
        args.end_time,
    )


def flatten_metrics(
    metrics,
    seed,
    policy_name,
    mitigation_name,
    args,
    tau,
    delta,
    mean_shock_duration,
):
    """Convert the nested metrics dictionary into a flat CSV row."""

    maximum_qos_loss = metrics.get(
        "maximum_qos_loss",
        metrics.get("max_qos_loss"),
    )

    row = {
        "instance_seed": seed,
        "policy": policy_name,
        "mitigation": mitigation_name,
        "tau": tau,
        "delta": delta,
        "reaction_delay": 2 * tau + delta,
        "tau_e": tau,
        "simulation_horizon": args.end_time,
        "mean_shock_duration": mean_shock_duration,
        "mean_qos": metrics["mean_qos"],
        "total_qos_degradation": metrics["total_qos_degradation"],
        "maximum_qos_loss": maximum_qos_loss,
        "total_resource_time_waste": metrics[
            "total_resource_time_waste"
        ],
        "mean_normalized_waste": metrics["mean_normalized_waste"],
    }

    for domain in DOMAINS:
        row[f"waste_{domain}"] = metrics[
            "per_domain_resource_time_waste"
        ][domain]
        row[f"normalized_waste_{domain}"] = metrics[
            "normalized_waste_per_domain"
        ][domain]

    for slice_name, value in metrics[
        "per_slice_qos_degradation"
    ].items():
        row[f"qos_degradation_{slice_name}"] = value

    for slice_name, value in metrics[
        "per_slice_max_qos_loss"
    ].items():
        row[f"maximum_qos_loss_{slice_name}"] = value

    return row


def run_experiments(args):
    rows = []

    for instance_index in range(args.num_instances):
        seed = args.seed + instance_index

        for mean_shock_duration in args.mean_shock_durations:
            config = ExperimentConfig(
                seed=seed,
                simulation_horizon=args.end_time,
                mean_shock_duration=mean_shock_duration,
            )

            # Generate once so all tau, delta, policy, and mitigation
            # configurations use exactly the same instance.
            slices, resources, shocks = generate_random_instance(config)

            for tau in args.tau_values:
                for delta in args.delta_values:
                    for policy_name in POLICIES:
                        for mitigation_name in MITIGATIONS:
                            metrics = run_one_configuration(
                                slices=slices,
                                resources=resources,
                                shocks=shocks,
                                args=args,
                                policy_name=policy_name,
                                mitigation_name=mitigation_name,
                                tau=tau,
                                delta=delta,
                            )

                            rows.append(
                                flatten_metrics(
                                    metrics,
                                    seed,
                                    policy_name,
                                    mitigation_name,
                                    args,
                                    tau,
                                    delta,
                                    mean_shock_duration,
                                )
                            )

        completed = instance_index + 1
        print(
            f"Completed instance {completed}/{args.num_instances} "
            f"(seed={seed})"
        )

    if not rows:
        raise ValueError("No experiment runs were generated.")

    output_path = Path(args.output)
    output_path.parent.mkdir(parents=True, exist_ok=True)

    fieldnames = list(rows[0].keys())

    with output_path.open("w", newline="", encoding="utf-8") as csv_file:
        writer = csv.DictWriter(csv_file, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)

    print(f"\nSaved {len(rows)} experiment runs to: {output_path}")


def parse_args():
    parser = argparse.ArgumentParser(
        description=(
            "Run batch experiments comparing allocation policies "
            "and mitigation strategies across delay and shock-duration values."
        )
    )

    parser.add_argument("--num-instances", type=int, default=300)
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--end-time", type=float, default=50.0)

    parser.add_argument(
        "--tau-values",
        type=float,
        nargs="+",
        default=[0.0, 1.0, 2.0, 4.0],
        help="Communication-delay values; tau_e is set equal to tau.",
    )
    parser.add_argument(
        "--delta-values",
        type=float,
        nargs="+",
        default=[0.0, 2.0, 4.0, 8.0],
        help="Centralized processing/actuation-delay values.",
    )
    parser.add_argument(
        "--mean-shock-durations",
        type=float,
        nargs="+",
        default=[4.0, 8.0, 12.0, 16.0],
        help="Mean shock durations to test.",
    )
    parser.add_argument(
        "--output",
        type=str,
        default="results/raw/combined_sensitivity.csv",
    )

    args = parser.parse_args()

    if args.num_instances <= 0:
        parser.error("--num-instances must be positive")

    if not math.isfinite(args.end_time) or args.end_time <= 0:
        parser.error("--end-time must be finite and positive")

    for name, values in (
        ("--tau-values", args.tau_values),
        ("--delta-values", args.delta_values),
        ("--mean-shock-durations", args.mean_shock_durations),
    ):
        if not all(math.isfinite(value) and value >= 0 for value in values):
            parser.error(f"All {name} values must be finite and non-negative")

        if len(set(values)) != len(values):
            parser.error(f"{name} must not contain duplicates")

    if any(duration <= 0 for duration in args.mean_shock_durations):
        parser.error("All mean shock durations must be positive")

    return args


if __name__ == "__main__":
    run_experiments(parse_args())
