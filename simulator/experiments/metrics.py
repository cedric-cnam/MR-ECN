
def calculate_metrics(
    simulation_results: dict,
    initial_capacities: dict,
    num_slices: int,
    simulation_horizon: float,
) -> dict:
    """
    Calculate normalized experiment metrics from simulator results.
    """

    if num_slices <= 0:
        raise ValueError("Number of slices must be positive.")

    if simulation_horizon <= 0:
        raise ValueError("Simulation horizon must be positive.")

    # QoS metrics
    qos_degradation = simulation_results[
        "per_slice_integrated_qos_degradation"
    ]

    total_qos_degradation = sum(qos_degradation.values())

    mean_qos = 1.0 - (
        total_qos_degradation
        / (num_slices * simulation_horizon)
    )

    mean_qos = max(0.0, min(1.0, mean_qos))

    # Resource waste metrics
    waste_per_domain = simulation_results[
        "per_domain_resource_time_waste"
    ]

    normalized_waste_per_domain = {}

    for domain, waste in waste_per_domain.items():
        capacity = initial_capacities[domain]

        if capacity <= 0:
            raise ValueError(
                f"Initial capacity for {domain} must be positive."
            )

        normalized_waste_per_domain[domain] = (
            waste / (capacity * simulation_horizon)
        )

    mean_normalized_waste = (
        sum(normalized_waste_per_domain.values())
        / len(normalized_waste_per_domain)
    )

    return {
        "total_qos_degradation": total_qos_degradation,
        "per_slice_qos_degradation": qos_degradation,
        "mean_qos": mean_qos,
        "maximum_qos_loss": simulation_results["maximum_qos_loss"],
        "per_slice_max_qos_loss": simulation_results[
            "per_slice_max_qos_loss"
        ],
        "total_resource_time_waste": simulation_results[
            "total_resource_time_waste"
        ],
        "per_domain_resource_time_waste": waste_per_domain,
        "normalized_waste_per_domain": normalized_waste_per_domain,
        "mean_normalized_waste": mean_normalized_waste,
    }
