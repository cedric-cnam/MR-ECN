
import argparse
import csv
import statistics
from pathlib import Path


METRICS = {
    "mean_qos": "higher",
    "maximum_qos_loss": "lower",
    "mean_normalized_waste": "lower",
}

CONFIGURATIONS = {
    ("max_min", "none"),
    ("max_min", "mrecn"),
    ("mood", "none"),
    ("mood", "mrecn"),
}

POLICY_COMPARISONS = {
    "Max-Min": {
        "baseline": ("max_min", "none"),
        "mrecn": ("max_min", "mrecn"),
    },
    "Mood": {
        "baseline": ("mood", "none"),
        "mrecn": ("mood", "mrecn"),
    },
}

TOLERANCE = 1e-10


def load_results(path):
    with Path(path).open("r", newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def summarize(values):
    return {
        "mean": statistics.mean(values),
        "median": statistics.median(values),
        "std_dev": statistics.stdev(values) if len(values) > 1 else 0.0,
    }


def analyze(rows):
    # Pair observations by parameters, instance seed, and configuration.
    paired = {}

    excluded_rows = 0

    for row in rows:
        tau = float(row["tau"])
        delta = float(row["delta"])
        duration = float(row["mean_shock_duration"])
        seed = int(row["instance_seed"])
        configuration = (row["policy"], row["mitigation"])

        if configuration not in CONFIGURATIONS:
            raise ValueError(
                f"Unexpected configuration: {configuration}"
            )

        # Check that MR-ECN and centralized control use the same tau.
        if "tau_e" in row and row["tau_e"]:
            tau_e = float(row["tau_e"])
            if abs(tau_e - tau) > 1e-12:
                raise ValueError(
                    f"tau_e ({tau_e}) differs from tau ({tau}) "
                    f"for seed {seed}."
                )

        # Exclude the configuration where centralized reallocation
        # is immediate and MR-ECN has no opportunity to act.
        if abs(tau) <= 1e-12 and abs(delta) <= 1e-12:
            excluded_rows += 1
            continue

        group = (tau, delta, duration)

        if group not in paired:
            paired[group] = {}

        if seed not in paired[group]:
            paired[group][seed] = {}

        if configuration in paired[group][seed]:
            raise ValueError(
                f"Duplicate result for tau={tau}, delta={delta}, "
                f"duration={duration}, seed={seed}, "
                f"configuration={configuration}"
            )

        paired[group][seed][configuration] = row

    # Ensure every seed has all four configurations for each parameter set.
    for group, instances in paired.items():
        for seed, results in instances.items():
            if set(results) != CONFIGURATIONS:
                missing = CONFIGURATIONS - set(results)
                raise ValueError(
                    f"Parameters {group}, seed={seed} is missing "
                    f"configurations: {missing}"
                )

    groups = sorted(paired)

    print(
        f"Analyzing {len(groups)} parameter combinations "
        f"after excluding {excluded_rows} zero-delay rows."
    )

    summary_rows = []

    for tau, delta, duration in groups:
        instances = paired[(tau, delta, duration)]

        print("\n" + "#" * 80)
        print(
            f"TAU={tau}, DELTA={delta}, "
            f"MEAN SHOCK DURATION={duration}"
        )
        print("#" * 80)

        for metric, direction in METRICS.items():
            print("\n" + "=" * 80)
            print(f"METRIC: {metric}")
            print(f"Preferred direction: {direction}")
            print("=" * 80)

            for policy_name, comparison in POLICY_COMPARISONS.items():
                baseline_config = comparison["baseline"]
                mrecn_config = comparison["mrecn"]

                baseline_values = []
                mrecn_values = []
                differences = []

                # Calculate paired differences using matching seeds.
                for results in instances.values():
                    baseline = float(results[baseline_config][metric])
                    mrecn = float(results[mrecn_config][metric])

                    baseline_values.append(baseline)
                    mrecn_values.append(mrecn)
                    differences.append(mrecn - baseline)

                baseline_stats = summarize(baseline_values)
                mrecn_stats = summarize(mrecn_values)
                difference_stats = summarize(differences)

                if direction == "higher":
                    mrecn_wins = sum(
                        d > TOLERANCE for d in differences
                    )
                    baseline_wins = sum(
                        d < -TOLERANCE for d in differences
                    )
                else:
                    mrecn_wins = sum(
                        d < -TOLERANCE for d in differences
                    )
                    baseline_wins = sum(
                        d > TOLERANCE for d in differences
                    )

                ties = sum(
                    abs(d) <= TOLERANCE for d in differences
                )
                total = len(differences)

                print(f"\n{policy_name}: MR-ECN effect")
                print(f"  Baseline mean: {baseline_stats['mean']:.6f}")
                print(f"  MR-ECN mean:   {mrecn_stats['mean']:.6f}")
                print(
                    f"  Mean paired difference (MR-ECN - baseline): "
                    f"{difference_stats['mean']:+.6f}"
                )
                print(
                    f"  Median paired difference: "
                    f"{difference_stats['median']:+.6f}"
                )
                print(
                    f"  Std. dev. of paired differences: "
                    f"{difference_stats['std_dev']:.6f}"
                )
                print(
                    f"  MR-ECN improves: {mrecn_wins}/{total} "
                    f"({100 * mrecn_wins / total:.1f}%)"
                )
                print(
                    f"  Baseline improves: {baseline_wins}/{total} "
                    f"({100 * baseline_wins / total:.1f}%)"
                )
                print(f"  Ties: {ties}/{total}")

                summary_rows.append({
                    "tau": tau,
                    "delta": delta,
                    "reaction_delay": 2 * tau + delta,
                    "mean_shock_duration": duration,
                    "metric": metric,
                    "policy": policy_name,
                    "baseline_mean": baseline_stats["mean"],
                    "mrecn_mean": mrecn_stats["mean"],
                    "mean_difference": difference_stats["mean"],
                    "median_difference": difference_stats["median"],
                    "std_dev_difference": difference_stats["std_dev"],
                    "mrecn_wins": mrecn_wins,
                    "baseline_wins": baseline_wins,
                    "ties": ties,
                    "mrecn_win_percentage": 100 * mrecn_wins / total,
                    "instances": total,
                })

    return summary_rows


def main():
    parser = argparse.ArgumentParser(
        description=(
            "Analyze MR-ECN effects on QoS and normalized resource waste "
            "across communication delay, processing delay, and shock duration."
        )
    )
    parser.add_argument(
        "--input",
        default="results/raw/combined_sensitivity.csv",
    )
    parser.add_argument(
        "--output",
        default="results/analysis/combined_sensitivity_summary.csv",
    )
    args = parser.parse_args()

    rows = load_results(args.input)

    if not rows:
        raise ValueError("The input CSV contains no experiment results.")

    summary_rows = analyze(rows)

    output_path = Path(args.output)
    output_path.parent.mkdir(parents=True, exist_ok=True)

    with output_path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(
            f,
            fieldnames=list(summary_rows[0].keys()),
        )
        writer.writeheader()
        writer.writerows(summary_rows)

    print(f"\nSummary saved to: {output_path}")


if __name__ == "__main__":
    main()
