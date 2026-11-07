"""
Minimal discrete-event simulator for cross-domain slice resource waste.

Model:
- 3 domains: radio (RB), network (BW), compute (vCPU)
- 3 slices with constant demand
- Initial allocation equals demand
- One domain/slice-specific capacity shock at t_shock
- Linear proportional dependency: a slice's service ratio is the minimum
  available-capacity/allocation ratio across its three domains
- Strategy-dependent reaction delay: T = signaling_rounds * tau + delta
- During the delay, allocation stays unchanged; at completion, this baseline
  model records the event but DOES NOT reallocate resources yet.
  This isolates the cost of delayed reaction before strategies are added.

Run:
    python minimal_slice_sim.py
"""

from __future__ import annotations

from dataclasses import dataclass
from heapq import heappush, heappop
from typing import Dict, List, Tuple
import math


DOMAINS = ("radio", "network", "compute")
RESOURCES = {"radio": "RB", "network": "BW", "compute": "vCPU"}


@dataclass(frozen=True)
class SliceSpec:
    name: str
    demand: Dict[str, float]


@dataclass
class ResourceConfig:
    availability: Dict[str, float]

@dataclass(frozen=True)
class Shock:
    start_time: float
    end_time: float
    slice_name: str
    domain: str
    capacity_fraction: float
    # The fraction of this slice's original allocated resource that remains
    # available to it after the shock.  This is slice-specific in this toy model.

@dataclass(frozen=True)
class Strategy:
    name: str
    tau: float
    delta: float
    p: int = 3

    def __post_init__(self):
        if not math.isfinite(self.tau) or self.tau < 0:
            raise ValueError(
                f"tau must be finite and non-negative; got {self.tau}"
            )

        if not math.isfinite(self.delta) or self.delta < 0:
            raise ValueError(
                f"delta must be finite and non-negative; got {self.delta}"
            )

        if self.p < 1:
            raise ValueError(
                f"p must be a positive integer; got {self.p}"
            )

        if self.p != len(DOMAINS):
            raise ValueError(
                f"This model has {len(DOMAINS)} domains; "
                f"got p={self.p}."
            )

    def reaction_delay(self) -> float:
        raise NotImplementedError

    def _slice_specs(self, slices):
        return slices.values() if isinstance(slices, dict) else slices

    def compute_congestion(self, slices, availability):
        slices = self._slice_specs(slices)
        congestion = {}

        for d in DOMAINS:
            total_demand = sum(s.demand[d] for s in slices)
            capacity = availability[d]

            if capacity > 0:
                congestion[d] = total_demand / capacity
            elif total_demand > 0:
                congestion[d] = float("inf")
            else:
                congestion[d] = 0.0

        return congestion

    def allocate(self, slices, availability):
        """
        Compute resource allocations given slice demands
        and current domain availability.

        Returns:
            allocations: per-slice, per-domain allocations
            congestion: congestion ratio per domain
            bottleneck: most congested domain
        """
        slices = self._slice_specs(slices)
        
        # 1. Compute congestion
        congestion = self.compute_congestion(slices, availability)

        # 2. Identify the bottleneck
        bottleneck = max(congestion, key=congestion.get)

        # 3. If feasible, allocate exactly the demand
        if all(mu <= 1.0 for mu in congestion.values()):
            allocations = {
                s.name: {
                    d: float(s.demand[d])
                    for d in DOMAINS
                }
                for s in slices
            }

        # 4. Otherwise, delegate to the variant
        else:
            allocations = self.allocate_congested(slices, availability, congestion, bottleneck)

        return allocations, congestion, bottleneck

    def allocate_congested(self, slices, availability, congestion, bottleneck):
        raise NotImplementedError


@dataclass(frozen=True)
class CentralizedStrategy(Strategy):
    def reaction_delay(self) -> float:
        return 2 * self.tau + self.delta

    #def allocate(self, slices, availability):
    #    raise NotImplementedError

class Simulator:
    def __init__(
        self,
        slices: List[SliceSpec],
        resources: ResourceConfig,
        shocks: List[Shock],
        strategy: Strategy,
        end_time: float = 50.0,
    ):
        # Validate inputs before initializing state.
        self._validate_inputs(slices, resources, shocks, end_time)

        self.strategy = strategy
        self.end_time = end_time

        # Slices and resources
        self.slices = {s.name: s for s in slices}
        self.initial_availability = dict(resources.availability)
        self.resources = ResourceConfig(
            availability=dict(resources.availability)
        )
        self.allocation, self.congestion, self.bottleneck = (
            self.strategy.allocate(
                self.slices,
                self.resources.availability,
            )
        )

        # Shock state
        self.shocks = list(shocks)
        self.active_shocks: Dict[Tuple[str, str], Dict[int, float]] = {}
        self.shock_losses: Dict[int, float] = {}       
        
        # Per-slice/domain capacity fractions.
        # All resources are initially fully available relative to allocation.
        self.available_fraction = {
            s.name: {d: 1.0 for d in DOMAINS} for s in slices
        }

        # Event queue and simulation log
        self.events: List[Tuple[float, int, str, dict]] = []
        self._counter = 0
        self.log: List[dict] = []

        initial_allocations = ";\n\t\t\t\t  ".join(
            f"{slice_name}: "
            + ", ".join(
                f"{domain}={amount:.2f} {RESOURCES[domain]}"
                for domain, amount in domain_allocations.items()
            )
            for slice_name, domain_allocations in self.allocation.items()
        )

        initial_congestion = ", ".join(
            f"{domain}={value:.4f}"
            for domain, value in self.congestion.items()
        )

        self.log.append({
            "time": 0,
            "event": "initial_allocation",
            "details": (
                f"Strategy '{self.strategy.name}'; "
                f"\n\t\t\t\t  congestion: {initial_congestion}; "
                f"\t  bottleneck={self.bottleneck}; "
                f"\n\t\t\t\t  allocations: \n\t\t\t\t  {initial_allocations}"
            ),
        })

        # Simulation metrics
        self.waste_metrics = {
            s.name: {d: 0.0 for d in DOMAINS} for s in slices
        }
        self.qos_metrics = {
            s.name: 0.0 for s in slices
        }
        self.last_metric_time = 0.0
        self.reaction_times = {}

        # Schedule shock and recovery events.
        for i, shock in enumerate(self.shocks, start=1):
            self._push(
                shock.start_time, "shock", {"shock_index": i}
            )
            self._push(
                shock.end_time, "shock_recovery", {"shock_index": i}
            )

            reaction_time = self.strategy.reaction_delay()
            self.reaction_times[f"shock_{i}"] = reaction_time

            self._push(
                shock.start_time + reaction_time,
                "reaction_complete",
                {"shock_index": i},
            )

    @staticmethod
    def _validate_inputs(slices, resources, shocks, end_time):
        """Validate simulation inputs before initialization."""

        # Simulation duration
        if not math.isfinite(end_time) or end_time < 0:
            raise ValueError(
                f"end_time must be finite and non-negative; got {end_time}"
            )

        # Slices
        if not slices:
            raise ValueError("At least one slice must be provided.")

        slice_names = [s.name for s in slices]

        if len(slice_names) != len(set(slice_names)):
            raise ValueError("Slice names must be unique.")

        for s in slices:
            missing = set(DOMAINS) - set(s.demand)
            extra = set(s.demand) - set(DOMAINS)

            if missing or extra:
                raise ValueError(
                    f"Invalid demand domains for slice '{s.name}'. "
                    f"Missing={sorted(missing)}, extra={sorted(extra)}"
                )

            for domain in DOMAINS:
                demand = s.demand[domain]

                if not math.isfinite(demand) or demand < 0:
                    raise ValueError(
                        f"Demand for slice '{s.name}' in domain '{domain}' "
                        f"must be finite and non-negative; got {demand}"
                    )

        # Resource capacities
        missing = set(DOMAINS) - set(resources.availability)
        extra = set(resources.availability) - set(DOMAINS)

        if missing or extra:
            raise ValueError(
                f"Invalid resource domains. "
                f"Missing={sorted(missing)}, extra={sorted(extra)}"
            )

        for domain in DOMAINS:
            capacity = resources.availability[domain]

            if not math.isfinite(capacity) or capacity < 0:
                raise ValueError(
                    f"Capacity for domain '{domain}' must be finite "
                    f"and non-negative; got {capacity}"
                )

        # Shocks
        known_slices = set(slice_names)

        for i, shock in enumerate(shocks, start=1):
            if shock.domain not in DOMAINS:
                raise ValueError(
                    f"Shock {i} has unknown domain '{shock.domain}'."
                )

            if shock.slice_name not in known_slices:
                raise ValueError(
                    f"Shock {i} references unknown slice "
                    f"'{shock.slice_name}'."
                )

            if (
                not math.isfinite(shock.start_time)
                or not math.isfinite(shock.end_time)
                or shock.start_time < 0
                or shock.end_time <= shock.start_time
            ):
                raise ValueError(
                    f"Shock {i} must have finite times satisfying "
                    f"0 <= start_time < end_time; "
                    f"got start={shock.start_time}, end={shock.end_time}"
                )

            if shock.end_time > end_time:
                raise ValueError(
                    f"Shock {i} ends at {shock.end_time}, "
                    f"after simulation end_time={end_time}."
                )

            if (
                not math.isfinite(shock.capacity_fraction)
                or not 0 <= shock.capacity_fraction <= 1
            ):
                raise ValueError(
                    f"Shock {i} capacity_fraction must be between 0 and 1; "
                    f"got {shock.capacity_fraction}"
                )

    def _push(self, time: float, event_type: str, payload: dict):
        self._counter += 1
        heappush(self.events, (time, self._counter, event_type, payload))

    
    def _effective_shock_loss(self, slice_name: str, domain: str) -> float:
        """
        Resource capacity lost for a slice/domain due to active shocks.
        Overlapping shocks use the minimum active capacity fraction.
        """
        active = self.active_shocks.get((slice_name, domain), {})

        if not active:
            return 0.0

        capacity_fraction = min(active.values())
        allocated = self.allocation[slice_name][domain]

        return allocated * (1.0 - capacity_fraction)

    
    def _apply_shock_capacity_change(self, slice_name: str, domain: str, previous_loss: float, current_loss: float,) -> float:
        """
        Update total domain availability based on the change in
        effective capacity lost by one slice.

        Returns the signed availability change.
        """
        loss_delta = current_loss - previous_loss
        new_availability = self.resources.availability[domain] - loss_delta

        # Protect against tiny floating-point errors.
        if abs(new_availability) < 1e-9:
            new_availability = 0.0

        if new_availability < -1e-9:
            raise RuntimeError(
                f"Shock loss exceeds available {domain} capacity."
            )

        self.resources.availability[domain] = new_availability

        return -loss_delta



    def _slice_service_ratio(self, slice_name: str) -> float:
        ratios = []
        for domain in DOMAINS:
            allocated = self.allocation[slice_name][domain]
            if allocated <= 0:
                ratios.append(1.0)
            else:
                ratios.append(self.available_fraction[slice_name][domain])
        return max(0.0, min(1.0, min(ratios)))

    
    def _instantaneous_waste(self, slice_name: str, domain: str) -> float:
        allocated = self.allocation[slice_name][domain]

        available = (
            allocated
            * self.available_fraction[slice_name][domain]
        )

        service_ratio = self._slice_service_ratio(slice_name)
        used = allocated * service_ratio

        return max(0.0, available - used)

    def _instantaneous_qos_degradation(self, slice_name: str) -> float:
        return 1.0 - self._slice_service_ratio(slice_name)

    def _integrate_until(self, time: float):
        dt = time - self.last_metric_time
        if dt < -1e-12:
            raise RuntimeError("Events are not chronological.")
        if dt > 0:
            for s in self.slices:
                self.qos_metrics[s] += self._instantaneous_qos_degradation(s) * dt

                for d in DOMAINS:
                    self.waste_metrics[s][d] += self._instantaneous_waste(s, d) * dt
        self.last_metric_time = time

    def run(self) -> dict:
        while self.events:
            time, _, event_type, payload = heappop(self.events)
            if time > self.end_time:
                break

            self._integrate_until(time)

            shock_index = payload.get("shock_index")
            shock = (
                self.shocks[shock_index - 1]
                if shock_index is not None
                else None
            )

            if event_type == "shock":
                s = shock.slice_name
                d = shock.domain
                key = (s, d)

                # Measure the effective loss before this shock starts.
                previous_loss = self._effective_shock_loss(s, d)

                self.active_shocks.setdefault(key, {})[shock_index] = (
                    shock.capacity_fraction
                )

                self._update_availability(s, d)

                # Measure the effective loss after this shock starts.
                current_loss = self._effective_shock_loss(s, d)
                
                capacity_change = self._apply_shock_capacity_change(s, d, previous_loss, current_loss)

                self.shock_losses[shock_index] = current_loss - previous_loss

                self.log.append({
                    "time": time,
                    "event": "resource_shock",
                    "details": (
                        f"Shock {shock_index}: {s}, {d} availability "
                        f"is {self.available_fraction[s][d]:.0%}; "
                        f"domain capacity lost: {-capacity_change:.2f}; "
                        f"remaining domain capacity: "
                        f"{self.resources.availability[d]:.2f}"
                    ),
                })

            elif event_type == "shock_recovery":
                s = shock.slice_name
                d = shock.domain
                key = (s, d)

                # Measure the effective loss before recovery.
                previous_loss = self._effective_shock_loss(s, d)

                active = self.active_shocks.get(key, {})
                active.pop(shock_index, None)

                if not active:
                    self.active_shocks.pop(key, None)

                self._update_availability(s, d)

                # Measure the effective loss after recovery.
                current_loss = self._effective_shock_loss(s, d)
                
                capacity_change = self._apply_shock_capacity_change(s, d, previous_loss, current_loss)

                self.log.append({
                    "time": time,
                    "event": "shock_recovery",
                    "details": (
                        f"Shock {shock_index}: {s}, {d} availability "
                        f"returns to {self.available_fraction[s][d]:.0%}; "
                        f"domain capacity restored: {capacity_change:.2f}; "
                        f"remaining domain capacity: "
                        f"{self.resources.availability[d]:.2f}"
                    ),
                })

            elif event_type == "reaction_complete":
                self.log.append({
                    "time": time,
                    "event": "reaction_complete",
                    "details": (
                        f"Shock {shock_index}: strategy "
                        f"'{self.strategy.name}' reaction delay elapsed. "
                        "No resource reallocation is performed."
                    ),
                })

        self._integrate_until(self.end_time)

        waste_per_slice = {}
        for s in self.slices:
            waste_per_slice[s] = {
                d: self.waste_metrics[s][d] for d in DOMAINS
            }

        waste_per_domain = {
            d: sum(self.waste_metrics[s][d] for s in self.slices)
            for d in DOMAINS
        }

        return {
            "per_slice_resource_time_waste": waste_per_slice,
            "per_domain_resource_time_waste": waste_per_domain,
            "total_resource_time_waste": sum(waste_per_domain.values()),
            "per_slice_integrated_qos_degradation": dict(self.qos_metrics),
            "event_log": self.log,
            "reaction_delays": dict(self.reaction_times),
            "end_time": self.end_time,
        }

    def _update_availability(self, slice_name: str, domain: str) -> None:
        active = self.active_shocks.get((slice_name, domain), {})
        self.available_fraction[slice_name][domain] = (
            min(active.values()) if active else 1.0
        )


def main():
    # Illustrative values only; replace with the scenario you want to study.
    slices = [
        SliceSpec("S1", {"radio": 100, "network": 10, "compute": 20}),
        SliceSpec("S2", {"radio": 60, "network": 8, "compute": 12}),
        SliceSpec("S3", {"radio": 80, "network": 6, "compute": 16}),
    ]

    resources = ResourceConfig({"radio": 1000, "network": 1000, "compute": 1000,})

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

    shocks = []

    strategy = CentralizedStrategy(name="centralized",tau=1.0, delta=2.0, p=3)

    sim = Simulator(
        slices=slices,
        resources=resources,
        shocks=shocks,
        strategy=strategy,
        end_time=50.0,
    )
    result = sim.run()

    print("Event log")
    for event in result["event_log"]:
        print(f"t={event['time']:6.2f} | {event['event']:20s} | {event['details']}")

    print("\nReaction delays:")
    for shock_name, delay in result["reaction_delays"].items():
        print(f"  {shock_name}: {delay:.2f} time units")

    print("\nResource-time waste by slice (resource-units × time-units)")
    for s, values in result["per_slice_resource_time_waste"].items():
        print(f"  {s}: " + ", ".join(f"{RESOURCES[d]}={v:.2f}" for d, v in values.items()))

    print("\nResource-time waste by domain")
    for d, value in result["per_domain_resource_time_waste"].items():
        print(f"  {d:8s} ({RESOURCES[d]:4s}): {value:.2f}")

    print(f"\nTotal resource-time waste: {result['total_resource_time_waste']:.2f}")

    print("\nQoS-time degradation by slice (QoS degradation × time-units)")
    for s, value in result["per_slice_integrated_qos_degradation"].items():
        print(f"  {s}: {value:.2f}")

if __name__ == "__main__":
    main()
