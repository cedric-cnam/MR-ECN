
from experiments.generators import (
    ExperimentConfig,
    generate_random_instance,
)


config = ExperimentConfig(seed=42)

slices, resources, shocks = generate_random_instance(config)

print("\n--- SLICES ---")
for slice_spec in slices:
    print(slice_spec.name, slice_spec.demand)

print("\n--- RESOURCE CAPACITIES ---")
print(resources.availability)

print("\n--- SHOCKS ---")
for shock in shocks:
    print(shock)

print("\n--- REPRODUCIBILITY CHECK ---")
slices2, resources2, shocks2 = generate_random_instance(config)

print("Same slices:", slices == slices2)
print("Same resources:", resources == resources2)
print("Same shocks:", shocks == shocks2)
