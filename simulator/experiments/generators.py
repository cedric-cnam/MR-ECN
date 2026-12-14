
import random
from dataclasses import dataclass
from typing import Tuple

from models.config import (
    DOMAINS,
    RESOURCES,
    SliceSpec,
    ResourceConfig,
    Shock,
)


@dataclass(frozen=True)
class ExperimentConfig:
    seed: int = 42
    simulation_horizon: float = 50.0
    mean_shock_duration: float = 8.0

    # Demand generation
    demand_multiplier_range: Tuple[float, float] = (0.5, 1.5)

    # Capacity relative to aggregate demand
    capacity_ratio_range: Tuple[float, float] = (0.6, 1.4)

    # Fraction of reference allocation remaining during a shock
    shock_fraction_range: Tuple[float, float] = (0.2, 0.8)

    # Shock duration is uniform around the target mean
    shock_duration_factor_range: Tuple[float, float] = (0.5, 1.5)


# Reference demand scales for each resource domain
BASE_DEMAND = {
    "radio": 100.0,
    "network": 10.0,
    "compute": 20.0,
}

NUM_SLICES = 3
NUM_SHOCKS = 3


def generate_random_instance(config: ExperimentConfig):
    """
    Generate one reproducible random simulation instance.

    Returns:
        slices: list of SliceSpec
        resources: ResourceConfig
        shocks: list of Shock
    """

    rng = random.Random(config.seed)

    # Validate basic configuration
    if config.simulation_horizon <= 0:
        raise ValueError("Simulation horizon must be positive.")

    if config.mean_shock_duration <= 0:
        raise ValueError("Mean shock duration must be positive.")

    duration_min_factor, duration_max_factor = (
        config.shock_duration_factor_range
    )

    if duration_min_factor <= 0 or duration_max_factor < duration_min_factor:
        raise ValueError("Invalid shock duration factor range.")

    max_duration = (
        duration_max_factor * config.mean_shock_duration
    )

    if max_duration > config.simulation_horizon:
        raise ValueError(
            "Maximum shock duration cannot exceed simulation horizon."
        )

    # 1. Generate slice demands
    demand_min, demand_max = config.demand_multiplier_range

    if demand_min <= 0 or demand_max < demand_min:
        raise ValueError("Invalid demand multiplier range.")

    slices = []

    for i in range(NUM_SLICES):
        demand = {}

        for domain in DOMAINS:
            multiplier = rng.uniform(demand_min, demand_max)
            demand[domain] = BASE_DEMAND[domain] * multiplier

        slices.append(
            SliceSpec(name=f"S{i + 1}", demand=demand)
        )

    # 2. Generate resource capacities relative to aggregate demand
    capacity_min, capacity_max = config.capacity_ratio_range

    if capacity_min <= 0 or capacity_max < capacity_min:
        raise ValueError("Invalid capacity ratio range.")

    availability = {}

    for domain in DOMAINS:
        aggregate_demand = sum(
            slice_spec.demand[domain] for slice_spec in slices
        )

        capacity_ratio = rng.uniform(capacity_min, capacity_max)

        availability[domain] = aggregate_demand * capacity_ratio

    resources = ResourceConfig(availability=availability)

    # 3. Generate exactly three shocks
    fraction_min, fraction_max = config.shock_fraction_range

    if not (0 < fraction_min <= fraction_max <= 1):
        raise ValueError("Invalid shock fraction range.")

    shocks = []

    for _ in range(NUM_SHOCKS):
        slice_name = rng.choice(slices).name
        domain = rng.choice(DOMAINS)

        duration_factor = rng.uniform(
            duration_min_factor,
            duration_max_factor,
        )
        duration = duration_factor * config.mean_shock_duration

        start_time = rng.uniform(
            0,
            config.simulation_horizon - duration,
        )
        end_time = start_time + duration

        capacity_fraction = rng.uniform(
            fraction_min,
            fraction_max,
        )

        shocks.append(
            Shock(
                start_time=start_time,
                end_time=end_time,
                slice_name=slice_name,
                domain=domain,
                capacity_fraction=capacity_fraction,
            )
        )

    return slices, resources, shocks
