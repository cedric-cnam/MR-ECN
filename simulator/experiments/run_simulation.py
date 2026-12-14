
import argparse

from models.config import RESOURCES
from simulator.engine import Simulator

from experiments.scenarios import (
    build_baseline_scenario,
    build_event_edge_cases_scenario,
    build_no_shocks_scenario,
    build_full_outage_scenario,
    build_overlapping_shocks_scenario,
    build_invalid_input_scenarios,
    build_congested_scenario,
    build_short_shock_scenario
)

from models.strategy_factory import STRATEGIES
from models.allocation_factory import ALLOCATION_POLICIES, build_allocation_policy
from models.mitigation_factory import MITIGATION_POLICIES, build_mitigation_policy

SCENARIOS = {
    "baseline": build_baseline_scenario,
    "no-shocks": build_no_shocks_scenario,
    "full-outage": build_full_outage_scenario,
    "overlapping-shocks": build_overlapping_shocks_scenario,
    "congested": build_congested_scenario,
    "short-shock": build_short_shock_scenario,
    "edge-case": build_event_edge_cases_scenario,
}


def main():
    parser = argparse.ArgumentParser(
        description="Run a simulation scenario."
    )
    parser.add_argument(
        "scenario",
        choices=[*SCENARIOS.keys(), "invalid"],
        help="Scenario to run.",
    )
    parser.add_argument(
        "--end-time",
        type=float,
        default=50.0,
        help="Simulation end time (default: 50.0).",
    )
    parser.add_argument(
        "--strategy",
        choices=STRATEGIES.keys(),
        default=None,
        help="Strategy to use (default: scenario's configured strategy).",
    )
    parser.add_argument(
        "--allocation-policy",
        choices=ALLOCATION_POLICIES.keys(),
        default=None,
        help="Allocation algorithm to use (default: scenario's configured policy).",
    )
    parser.add_argument(
        "--mitigation",
        choices=MITIGATION_POLICIES.keys(),
        default="none",
        help="Mitigation policy to use (default: none).",
    )
    parser.add_argument(
        "--tau-e",
        type=float,
        default=1.0,
        help="MR-ECN activation delay (default: 1.0).",
    )

    args = parser.parse_args()

    if args.scenario == "invalid":
        for name, scenario_data in build_invalid_input_scenarios():
            print(f"\nTesting invalid scenario: {name}")
            try:
                slices, resources, shocks, strategy = scenario_data
                Simulator(
                    slices=slices,
                    resources=resources,
                    shocks=shocks,
                    strategy=strategy,
                    end_time=args.end_time,
                )
                print("ERROR: Invalid scenario was accepted.")
            except (ValueError, TypeError) as exc:
                print(f"Validation failed as expected: {exc}")
        return

    slices, resources, shocks, strategy = SCENARIOS[args.scenario]()

    # Select the strategy class.
    strategy_class = (
        STRATEGIES[args.strategy]
        if args.strategy is not None
        else type(strategy)
    )

    # Select the allocation policy.
    allocation_policy = (
        build_allocation_policy(args.allocation_policy)
        if args.allocation_policy is not None
        else strategy.allocation_policy
    )

    # Rebuild the strategy, preserving its configured parameters.
    strategy = strategy_class(
        name=strategy.name,
        tau=strategy.tau,
        delta=strategy.delta,
        p=strategy.p,
        allocation_policy=allocation_policy,
    )

    # Select the mitigation policy.
    mitigation = build_mitigation_policy(
        args.mitigation,
        **({"tau_e": args.tau_e} if args.mitigation == "mrecn" else {}),
    )

    sim = Simulator(
        slices=slices,
        resources=resources,
        shocks=shocks,
        strategy=strategy,
        end_time=args.end_time,
        mitigation=mitigation,
    )

    result = sim.run()

    print(f"Scenario: {args.scenario}")
    print(f"Simulation end time: {args.end_time}")

    print(f"\nDomain Resources:")
    for domain, capacity in resources.availability.items():
        print(f"  {domain}: {capacity:.2f} {RESOURCES[domain]}")

    print(f"\nSlice Demands:")
    for slice in slices:
        print(f"  {slice.name}: {slice.demand}")

    print("\nEvent log")
    for event in result["event_log"]:
        print(
            f"t={event['time']:6.2f} | "
            f"{event['event']:20s} | {event['details']}"
        )

    #print("\nReaction delays:")
    #for shock_name, delay in result["reaction_delays"].items():
    #    print(f"  {shock_name}: {delay:.2f} time units")

    print("\nResource-time waste by slice "
          "(resource-units × time-units)")
    for s, values in result["per_slice_resource_time_waste"].items():
        print(
            f"  {s}: "
            + ", ".join(
                f"{RESOURCES[d]}={v:.2f}"
                for d, v in values.items()
            )
        )

    print("\nResource-time waste by domain")
    for d, value in result["per_domain_resource_time_waste"].items():
        print(
            f"  {d:8s} ({RESOURCES[d]:4s}): {value:.2f}"
        )

    print(
        f"\nTotal resource-time waste: "
        f"{result['total_resource_time_waste']:.2f}"
    )

    print("\nQoS-time degradation by slice "
          "(QoS degradation × time-units)")
    for s, value in result[
        "per_slice_integrated_qos_degradation"
    ].items():
        print(f"  {s}: {value:.2f}")


if __name__ == "__main__":
    main()
