
from experiments.scenarios import build_event_edge_cases_scenario
from experiments.metrics import calculate_metrics
from simulator.engine import Simulator


slices, resources, shocks, strategy = (
    build_event_edge_cases_scenario()
)

end_time = 50.0

simulator = Simulator(
    slices=slices,
    resources=resources,
    shocks=shocks,
    strategy=strategy,
    end_time=end_time,
)

results = simulator.run()

metrics = calculate_metrics(
    simulation_results=results,
    initial_capacities=resources.availability,
    num_slices=len(slices),
    simulation_horizon=end_time,
)

print("\n--- EVALUATION METRICS ---")

for name, value in metrics.items():
    print(f"{name}: {value}")
