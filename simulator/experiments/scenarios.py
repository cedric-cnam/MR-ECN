from models.config import (
    SliceSpec,
    ResourceConfig,
    Shock,
)
from models.strategy_factory import build_strategy


def build_slices(slice_definitions=None):
    """Create fresh slices, using standard definitions by default."""

    if slice_definitions is None:
        slice_definitions = [
            ("S1", {"radio": 100, "network": 10, "compute": 20}),
            ("S2", {"radio": 60, "network": 8, "compute": 12}),
            ("S3", {"radio": 80, "network": 6, "compute": 16}),
        ]

    return [
        SliceSpec(name, demand.copy())
        for name, demand in slice_definitions
    ]


def build_resources(overrides=None):
    """Return fresh resource capacities."""

    availability = {
        "radio": 1000,
        "network": 1000,
        "compute": 1000,
    }

    if overrides:
        availability.update(overrides)

    return ResourceConfig(availability)


def build_baseline_scenario():
    """Original scenario with two shocks affecting different slices."""
    shocks = [
        Shock(
            start_time=10.0,
            end_time=20.0,
            slice_name="S2",
            domain="network",
            capacity_fraction=0.4,
        ),
        Shock(
            start_time=15.0,
            end_time=25.0,
            slice_name="S3",
            domain="network",
            capacity_fraction=0.2,
        ),
    ]

    return (
        build_slices(),
        build_resources(),
        shocks,
        build_strategy(),
    )


def build_no_shocks_scenario():
    """No shocks: all slices should receive their full allocated service."""
    return (
        build_slices(),
        build_resources(),
        [],
        build_strategy(),
    )


def build_full_outage_scenario():
    """S2 loses all service in the network domain between t=10 and t=20."""
    shocks = [
        Shock(
            start_time=10.0,
            end_time=20.0,
            slice_name="S2",
            domain="network",
            capacity_fraction=0.0,
        ),
    ]

    return (
        build_slices(),
        build_resources(),
        shocks,
        build_strategy(),
    )


def build_overlapping_shocks_scenario():
    """
    Two shocks affect the same slice and domain.

    Shock 1 leaves 60% available from t=10 to t=25.
    Shock 2 leaves 20% available from t=15 to t=20.

    Expected effective availability:
        t < 10: 100%
        10 <= t < 15: 60%
        15 <= t < 20: 20%
        20 <= t < 25: 60%
        t >= 25: 100%
    """
    shocks = [
        Shock(
            start_time=10.0,
            end_time=25.0,
            slice_name="S2",
            domain="network",
            capacity_fraction=0.6,
        ),
        Shock(
            start_time=15.0,
            end_time=20.0,
            slice_name="S2",
            domain="network",
            capacity_fraction=0.2,
        ),
    ]

    return (
        build_slices(),
        build_resources(),
        shocks,
        build_strategy(),
    )


def build_invalid_input_scenarios():
    """
    Return invalid configurations for testing validation.

    Each entry contains a name, a scenario tuple, and the expected
    validation failure. Use these to test your Simulator constructor.
    """
    cases = []

    # 1. Negative resource capacity
    resources = build_resources()
    resources.availability["radio"] = -1.0
    cases.append((
        "negative_capacity",
        (
            build_slices(),
            resources,
            [],
            build_strategy(),
        ),
    ))

    # 2. Missing domain in a slice's demand
    slices = build_slices()
    slices[0] = SliceSpec(
        "S1",
        {"radio": 100, "network": 10},
    )
    cases.append((
        "missing_demand_domain",
        (
            slices,
            build_resources(),
            [],
            build_strategy(),
        ),
    ))

    # 3. Duplicate slice name
    slices = build_slices()
    slices.append(
        SliceSpec(
            "S1",
            {"radio": 1, "network": 1, "compute": 1},
        )
    )
    cases.append((
        "duplicate_slice_name",
        (
            slices,
            build_resources(),
            [],
            build_strategy(),
        ),
    ))

    # 4. Negative shock start time
    shocks = [
        Shock(
            start_time=-1.0,
            end_time=5.0,
            slice_name="S2",
            domain="network",
            capacity_fraction=0.5,
        ),
    ]
    cases.append((
        "negative_shock_start",
        (
            build_slices(),
            build_resources(),
            shocks,
            build_strategy(),
        ),
    ))

    # 5. Shock fraction above 1
    shocks = [
        Shock(
            start_time=1.0,
            end_time=5.0,
            slice_name="S2",
            domain="network",
            capacity_fraction=1.1,
        ),
    ]
    cases.append((
        "invalid_capacity_fraction",
        (
            build_slices(),
            build_resources(),
            shocks,
            build_strategy(),
        ),
    ))

    return cases



def build_congested_scenario():
    """Congested network with a multiple overlapping shocks."""
    slices = build_slices()

    resources = ResourceConfig({
        "radio": 1000,
        "network": 15,
        "compute": 1000,
    })

    shocks = [
        Shock(
            start_time=10.0,
            end_time=20.0,
            slice_name="S2",
            domain="radio",
            capacity_fraction=0.4,
        ),
        Shock(
            start_time=14.0,
            end_time=25.0,
            slice_name="S3",
            domain="network",
            capacity_fraction=0.2,
        ),
        Shock(
            start_time=15.0,
            end_time=21.0,
            slice_name="S2",
            domain="network",
            capacity_fraction=0.2,
        ),
    ]

    return (
        slices,
        resources,
        shocks,
        build_strategy(),
    )

def build_short_shock_scenario():
    """Congested network with a single brief shock."""
    slices = build_slices()

    resources = ResourceConfig({
        "radio": 1000,
        "network": 15,
        "compute": 1000,
    })

    shocks = [
        Shock(
            start_time=10.0,
            end_time=11.0,
            slice_name="S2",
            domain="radio",
            capacity_fraction=0.4,
        ),
    ]

    return (
        slices,
        resources,
        shocks,
        build_strategy(),
    )


def build_event_edge_cases_scenario():
    """Test simultaneous events, pending recoveries, short shocks,
    and a new shock arriving exactly when reallocation is due.
    """
    slices = build_slices()

    resources = ResourceConfig({
        "radio": 1000,
        "network": 15,
        "compute": 1000,
    })

    shocks = [
        # A: Recovers at exactly the time B starts.
        Shock(
            start_time=10.0,
            end_time=14.0,
            slice_name="S2",
            domain="radio",
            capacity_fraction=0.4,
        ),

        # B: Short shock; recovery occurs while reallocation is pending.
        Shock(
            start_time=14.0,
            end_time=16.0,
            slice_name="S3",
            domain="network",
            capacity_fraction=0.2,
        ),

        # C: Starts exactly when the pending reallocation is due.
        Shock(
            start_time=20.0,
            end_time=22.0,
            slice_name="S2",
            domain="network",
            capacity_fraction=0.2,
        ),
    ]

    return (
        slices,
        resources,
        shocks,
        build_strategy(),
    )
