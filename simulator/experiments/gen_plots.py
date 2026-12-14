
from pathlib import Path

import numpy as np
import pandas as pd
import matplotlib

# Non-interactive backend: saves figures without opening a GUI.
matplotlib.use("Agg")

import matplotlib.pyplot as plt


# --------------------------------------------------
# Project paths and configuration
# --------------------------------------------------

PROJECT_ROOT = Path(__file__).resolve().parent.parent

INPUT_FILE = (
    PROJECT_ROOT
    / "results"
    / "analysis"
    / "combined_sensitivity_summary.csv"
)

OUTPUT_DIR = PROJECT_ROOT / "results" / "plots"
OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

FIXED_DELTA = 2.0
FIXED_TAU = 1.0

# Policies to plot. "Average" gives equal weight to Max-Min and Mood.
POLICIES = ["Max-Min", "Mood", "Average"]

# Colour-blind-friendlier diverging palette.
COLOUR_MAP = "PuOr"


# --------------------------------------------------
# Load and validate data
# --------------------------------------------------

df = pd.read_csv(INPUT_FILE)

required_columns = {
    "tau",
    "delta",
    "mean_shock_duration",
    "metric",
    "policy",
    "baseline_mean",
    "mrecn_mean",
}

missing = required_columns - set(df.columns)

if missing:
    raise ValueError(
        f"Missing required CSV columns: {sorted(missing)}"
    )


# --------------------------------------------------
# Metric definitions
# --------------------------------------------------

# Each metric is transformed so that:
#   waste: positive = reduction in waste
#   mean QoS: positive = QoS improvement
#   maximum QoS loss: positive = increase in worst-case loss

METRICS = {
    "mean_normalized_waste": {
        "filename": "waste",
        "colourbar": "Reduction in normalized resource waste (%)",
        "description": "Waste reduction",
    },
    "mean_qos": {
        "filename": "mean_qos",
        "colourbar": "Change in mean QoS (%)",
        "description": "Change in mean QoS",
    },
    "maximum_qos_loss": {
        "filename": "maximum_qos_loss",
        "colourbar": "Change in maximum QoS loss (%)",
        "description": "Change in maximum QoS loss",
    },
}


# --------------------------------------------------
# Calculate metric differences
# --------------------------------------------------

def calculate_metric(data, metric):
    result = data.copy()

    if metric == "mean_normalized_waste":
        result["effect"] = np.where(
            result["baseline_mean"] > 0,
            100.0 * (
                result["baseline_mean"] - result["mrecn_mean"]
            ) / result["baseline_mean"],
            np.nan,
        )

    elif metric == "mean_qos":
        result["effect"] = 100.0 * (
            result["mrecn_mean"] - result["baseline_mean"]
        )

    elif metric == "maximum_qos_loss":
        result["effect"] = 100.0 * (
            result["mrecn_mean"] - result["baseline_mean"]
        )

    else:
        raise ValueError(f"Unknown metric: {metric}")

    return result


# --------------------------------------------------
# Prepare policy-specific datasets
# --------------------------------------------------

def get_policy_data(data, metric, policy):
    selected = data[data["metric"] == metric].copy()

    if selected.empty:
        raise ValueError(
            f"No data found for metric '{metric}'. "
            f"Available metrics: {sorted(data['metric'].dropna().unique())}"
        )

    if policy == "Average":
        # Equal-weight average of Max-Min and Mood.
        selected = (
            selected.groupby(
                ["tau", "delta", "mean_shock_duration"],
                as_index=False,
            )[["baseline_mean", "mrecn_mean"]]
            .mean()
        )

    else:
        selected = selected[selected["policy"] == policy].copy()

        if selected.empty:
            raise ValueError(
                f"No data found for policy '{policy}' "
                f"and metric '{metric}'."
            )

        selected = (
            selected.groupby(
                ["tau", "delta", "mean_shock_duration"],
                as_index=False,
            )[["baseline_mean", "mrecn_mean"]]
            .mean()
        )

    return calculate_metric(selected, metric)


# --------------------------------------------------
# Prepare heatmap matrices
# --------------------------------------------------

def make_heatmap(data, x_column, fixed_column, fixed_value):
    selected = data[
        np.isclose(data[fixed_column], fixed_value)
    ]

    if selected.empty:
        raise ValueError(
            f"No data found for {fixed_column}={fixed_value}"
        )

    return (
        selected.pivot(
            index="mean_shock_duration",
            columns=x_column,
            values="effect",
        )
        .sort_index()
        .sort_index(axis=1)
    )


def prepare_heatmaps(data):
    heatmap_tau = make_heatmap(
        data,
        x_column="tau",
        fixed_column="delta",
        fixed_value=FIXED_DELTA,
    )

    heatmap_delta = make_heatmap(
        data,
        x_column="delta",
        fixed_column="tau",
        fixed_value=FIXED_TAU,
    )

    return heatmap_tau, heatmap_delta


# --------------------------------------------------
# Plotting
# --------------------------------------------------

def plot_heatmap(ax, matrix, title, xlabel, colour_limit):
    values = matrix.to_numpy()

    
    image = ax.imshow(
        values,
        aspect="auto",
        origin="lower",
        cmap="PuOr_r",
        vmin=-colour_limit,
        vmax=colour_limit,
        interpolation="nearest",
        alpha=0.72,
    )

    ax.set_title(title)
    ax.set_xlabel(xlabel, fontsize=12)
    ax.set_ylabel("Mean shock duration", fontsize=12)

    ax.tick_params(axis="both", labelsize=11)
    ax.set_xticks(np.arange(len(matrix.columns)))
    ax.set_xticklabels(matrix.columns)

    ax.set_yticks(np.arange(len(matrix.index)))
    ax.set_yticklabels(matrix.index)

    # Choose annotation colour based on cell brightness.
    cmap = plt.get_cmap("PuOr_r")
    norm = plt.Normalize(
        vmin=-colour_limit,
        vmax=colour_limit,
    )

    for row in range(values.shape[0]):
        for col in range(values.shape[1]):
            value = values[row, col]

            if np.isfinite(value):
                rgba = cmap(norm(value))
                brightness = (
                    0.299 * rgba[0]
                    + 0.587 * rgba[1]
                    + 0.114 * rgba[2]
                )

                text_colour = "white" if brightness < 0.48 else "black"

                ax.text(
                    col,
                    row,
                    f"{value:.2f}",
                    ha="center",
                    va="center",
                    fontsize=12,
                    fontweight="medium",
                    color=text_colour,
                )

    return image


# --------------------------------------------------
# Generate figures for all metrics and policies
# --------------------------------------------------

for metric, settings in METRICS.items():

    # Prepare all policy data first, so that all figures
    # for this metric use the same colour scale.
    policy_heatmaps = {}

    all_values = []

    for policy in POLICIES:
        policy_data = get_policy_data(df, metric, policy)

        heatmap_tau, heatmap_delta = prepare_heatmaps(
            policy_data
        )

        policy_heatmaps[policy] = (
            heatmap_tau,
            heatmap_delta,
        )

        all_values.extend([
            heatmap_tau.to_numpy().ravel(),
            heatmap_delta.to_numpy().ravel(),
        ])

    all_values = np.concatenate(all_values)
    all_values = all_values[np.isfinite(all_values)]

    if len(all_values) == 0:
        raise ValueError(
            f"No valid values available for metric '{metric}'."
        )

    # Symmetric scale centred at zero, shared across policies
    # and both heatmaps.
    colour_limit = max(
        abs(all_values.min()),
        abs(all_values.max()),
    )

    if colour_limit == 0:
        colour_limit = 1.0

    for policy in POLICIES:

        heatmap_tau, heatmap_delta = policy_heatmaps[policy]

        fig, axes = plt.subplots(
            1,
            2,
            figsize=(10, 4.2),
            constrained_layout=True,
        )

        fig.set_constrained_layout_pads(w_pad=0.2, h_pad=0.1, wspace=0.15)

        image = plot_heatmap(
            axes[0],
            heatmap_tau,
            rf"Fixed $\delta={FIXED_DELTA:g}$",
            r"Notification delay $\tau$",
            colour_limit,
        )

        plot_heatmap(
            axes[1],
            heatmap_delta,
            rf"Fixed $\tau={FIXED_TAU:g}$",
            r"Centralized computation time $\delta$",
            colour_limit,
        )

        fig.suptitle(
            f"{settings['description']}",
            fontsize=15,
        )

        '''
        colorbar = fig.colorbar(
            image,
            ax=axes,
            shrink=0.85,
            pad=0.03,
        )

        colorbar.set_label(settings["colourbar"], fontsize=12,)
        colorbar.ax.tick_params(labelsize=10)
        '''

        # Save publication-quality figures.
        filename = (
            f"mr_ecn_{settings['filename']}_"
            f"{policy.lower().replace('-', '_')}"
        )

        fig.savefig(
            OUTPUT_DIR / f"{filename}.pdf",
            bbox_inches="tight",
        )

        fig.savefig(
            OUTPUT_DIR / f"{filename}.png",
            dpi=300,
            bbox_inches="tight",
        )

        plt.close(fig)

        print(f"Generated: {filename}")


print(f"\nAll figures saved to: {OUTPUT_DIR}")
