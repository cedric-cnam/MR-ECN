from heapq import heappop, heappush
import math
import time
from typing import Dict, List, Tuple

from simulator.events import EventType, LogType
from simulator.formatters import format_allocations, format_congestion

from models.config import (
    DOMAINS,
    SliceSpec,
    ResourceConfig,
    Shock,
)
from models.strategy import Strategy
from models.mitigation import NoMitigation
from simulator.mitigation_manager import MitigationManager


class Simulator:
    def __init__(
        self,
        slices: List[SliceSpec],
        resources: ResourceConfig,
        shocks: List[Shock],
        strategy: Strategy,
        end_time: float = 50.0,
        mitigation=None,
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
        self.reference_allocation = {
            slice_name: dict(domain_allocations)
            for slice_name, domain_allocations in self.allocation.items()
        }

        self.mitigation = mitigation if mitigation is not None else NoMitigation()
        self.mitigation_manager = MitigationManager(self.mitigation)
        self.mitigation_generations = {i: 0 for i in range(1, len(self.shocks) + 1)}   # Invalidates pending MR-ECN events after reallocation.
        
        # Per-slice/domain capacity fractions.
        # All resources are initially fully available relative to allocation.
        self.available_fraction = {
            s.name: {d: 1.0 for d in DOMAINS} for s in slices
        }

        # Event queue and simulation log
        self.events: List[Tuple[float, int, int, EventType, dict]] = []
        self._counter = 0
        self.log: List[dict] = []

        initial_allocations = format_allocations(self.allocation)
        initial_congestion = format_congestion(self.congestion)

        self.log.append({
            "time": 0,
            "event": LogType.INITIAL_ALLOCATION.value,
            "details": (
                f"Strategy '{self.strategy.name}'; Allocation Policy: {type(self.strategy.allocation_policy).__name__}"
                f"\n\t\t\t\t  congestion: {initial_congestion}; "
                f"\t  bottleneck={self.bottleneck}; "
                f"\n\t\t\t\t  allocations: \n {initial_allocations}"
            ),
        })

        # Simulation metrics
        self.waste_metrics = {
            s.name: {d: 0.0 for d in DOMAINS} for s in slices
        }
        self.qos_metrics = {
            s.name: 0.0 for s in slices
        }
        self.max_qos_loss = {
            s.name: 0.0 for s in slices
        }
        self.last_metric_time = 0.0
        
        self.reaction_times = {}
        # Global pending reallocation state
        self.pending_reallocation_time = None
        self.reaction_generation = 0

        # Schedule all initial events
        self._schedule_initial_events()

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

    def _schedule_initial_events(self):
        """Schedule all shock, recovery and mitigation events."""

        for i, shock in enumerate(self.shocks, start=1):
            self._push(shock.start_time, EventType.SHOCK, {"shock_index": i})
            self._push(shock.end_time, EventType.SHOCK_RECOVERY, {"shock_index": i})

            self.reaction_times[f"shock_{i}"] = self.strategy.reaction_delay()

            if self.mitigation.enabled:
                delay = self.mitigation.activation_delay()

                self._push(
                    shock.start_time + delay, EventType.MRECN_ACTIVATION,
                    {"shock_index": i, "generation": self.mitigation_generations[i]},
                )

                self._push(
                    shock.end_time + delay, EventType.MRECN_CLEARANCE,
                    {"shock_index": i, "generation": self.mitigation_generations[i]},
                )

    def _push(self, time: float, event_type: EventType, payload: dict) -> None:
        try:
            event_type = EventType(event_type)
        except ValueError as exc:
            valid_types = ", ".join(event.value for event in EventType)
            raise ValueError(
                f"Unknown event type {event_type!r}. "
                f"Expected one of: {valid_types}"
            ) from exc

        # Handle event priorities
        priorities = {
            EventType.SHOCK: 0,
            EventType.SHOCK_RECOVERY: 0,
            EventType.REACTION_COMPLETE: 1,
            EventType.MRECN_CLEARANCE: 2,
            EventType.MRECN_ACTIVATION: 3,
        }

        priority = priorities[event_type]

        self._counter += 1
        heappush(
            self.events,
            (time, priority, self._counter, event_type, payload)
        )


    def _schedule_reallocation(self, time: float) -> None:
        delay = self.strategy.reaction_delay()

        # Every new shock postpones the pending reaction.
        self.pending_reallocation_time = time + delay
        self.reaction_generation += 1

        self._push(
            self.pending_reallocation_time,
            EventType.REACTION_COMPLETE,
            {"generation": self.reaction_generation}
        )

    
    def _effective_shock_loss(self, slice_name: str, domain: str) -> float:
        """
        Resource capacity lost for a slice/domain due to active shocks.
        Overlapping shocks use the minimum active capacity fraction.
        The reference allocation stays fixed while any shock is active.
        """
        active = self.active_shocks.get((slice_name, domain), {})

        if not active:
            return 0.0

        capacity_fraction = min(active.values())
        reference_allocation = self.reference_allocation[slice_name][domain]

        return reference_allocation * (1.0 - capacity_fraction)

    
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


    def _effective_allocation(self, slice_name: str, domain: str) -> float:
        """Return the allocation after applying temporary mitigation."""
        multiplier = self.mitigation_manager.effective_multiplier(
            slice_name,
            domain,
        )
        return self.allocation[slice_name][domain] * multiplier


    def _slice_service_ratio(self, slice_name: str) -> float:
        ratios = []

        for domain in DOMAINS:
            allocated = self.allocation[slice_name][domain]
            if allocated <= 0:
                continue

            effective = self._effective_allocation(slice_name, domain)
            available_fraction = self.available_fraction[slice_name][domain]

            ratio = effective * available_fraction / allocated
            ratios.append(ratio)

        if not ratios:
            return 1.0

        return max(0.0, min(1.0, min(ratios)))

    
    def _instantaneous_waste(self, slice_name: str, domain: str) -> float:
        allocated = self.allocation[slice_name][domain]
        effective = self._effective_allocation(slice_name, domain)
        available_fraction = self.available_fraction[slice_name][domain]

        available = effective * available_fraction

        service_ratio = self._slice_service_ratio(slice_name)
        used = allocated * service_ratio

        return max(0.0, available - used)
    
    
    def _slice_qos_service_ratio(self, slice_name: str) -> float:
        ratios = []

        for domain in DOMAINS:
            reference = self.reference_allocation[slice_name][domain]
            effective = self._effective_allocation(slice_name, domain)
            available_fraction = self.available_fraction[slice_name][domain]

            if reference <= 0:
                ratios.append(1.0)
            else:
                delivered = effective * available_fraction
                ratio = delivered / reference
                ratios.append(max(0.0, min(1.0, ratio)))

        return min(ratios)


    def _instantaneous_qos_degradation(self, slice_name: str) -> float:
        return 1.0 - self._slice_qos_service_ratio(slice_name)

    def _integrate_until(self, time: float):
        dt = time - self.last_metric_time
        if dt < -1e-12:
            raise RuntimeError("Events are not chronological.")
        if dt > 0:
            for s in self.slices:
                instantaneous_qos_loss = self._instantaneous_qos_degradation(s)
                self.qos_metrics[s] += instantaneous_qos_loss * dt
                self.max_qos_loss[s] = max(self.max_qos_loss[s], instantaneous_qos_loss)

                for d in DOMAINS:
                    self.waste_metrics[s][d] += self._instantaneous_waste(s, d) * dt
        self.last_metric_time = time

    
    def _handle_shock(self, time: float, shock_index: int, shock) -> None:
        slice_name = shock.slice_name
        domain = shock.domain
        key = (slice_name, domain)

        previous_loss = self._effective_shock_loss(slice_name, domain)

        self.active_shocks.setdefault(key, {})[shock_index] = (
            shock.capacity_fraction
        )

        self._update_availability(slice_name, domain)

        current_loss = self._effective_shock_loss(slice_name, domain)
        capacity_change = self._apply_shock_capacity_change(
            slice_name,
            domain,
            previous_loss,
            current_loss,
        )

        self.shock_losses[shock_index] = current_loss - previous_loss

        self.log.append({
            "time": time,
            "event": LogType.RESOURCE_SHOCK.value,
            "details": (
                f"Shock {shock_index}: {slice_name}, {domain} availability "
                f"is {self.available_fraction[slice_name][domain]:.0%}; "
                f"domain capacity lost: {-capacity_change:.2f}; "
                f"remaining domain capacity: "
                f"{self.resources.availability[domain]:.2f}"
            ),
        })

        self._schedule_reallocation(time)


    def _handle_shock_recovery(self, time: float, shock_index: int, shock) -> None:
        slice_name = shock.slice_name
        domain = shock.domain
        key = (slice_name, domain)

        previous_loss = self._effective_shock_loss(slice_name, domain)

        active = self.active_shocks.get(key, {})
        active.pop(shock_index, None)

        if not active:
            self.active_shocks.pop(key, None)

        self._update_availability(slice_name, domain)

        current_loss = self._effective_shock_loss(slice_name, domain)
        capacity_change = self._apply_shock_capacity_change(slice_name, domain, previous_loss, current_loss)

        self.log.append({
            "time": time,
            "event": LogType.SHOCK_RECOVERY.value,
            "details": (
                f"Shock {shock_index}: {slice_name}, {domain} availability "
                f"returns to {self.available_fraction[slice_name][domain]:.0%}; "
                f"domain capacity restored: {capacity_change:.2f}; "
                f"remaining domain capacity: "
                f"{self.resources.availability[domain]:.2f}"
            ),
        })

        self._schedule_reallocation(time)


    def _handle_reaction_complete(self, time: float, generation: int) -> None:
        # Ignore obsolete reaction events.
        if generation != self.reaction_generation:
            return
        
        # Confirm pending reallocation.
        if self.pending_reallocation_time is None:
            return
        
        # Clear temporary mitigation adjustments.
        self.mitigation_manager.clear_all()
        
        # Invalidate pending MR-ECN events for shocks that have already started.
        for shock_index, shock in enumerate(self.shocks, start=1):
            if shock.start_time <= time:
                self.mitigation_generations[shock_index] += 1

        # Cancel any pending reallocation state.
        self.pending_reallocation_time = None

        self.allocation, self.congestion, self.bottleneck = (
            self.strategy.allocate(
                self.slices,
                self.resources.availability
            )
        )

        # After reallocation, available fractions are restored, 
        # as the shock is mutualised across slices.
        for slice_name in self.slices:
            for domain in DOMAINS:
                self.available_fraction[slice_name][domain] = 1.0

        allocation_summary = format_allocations(self.allocation)
        congestion_summary = format_congestion(self.congestion)

        self.log.append({
            "time": time,
            "event": LogType.REALLOCATION.value,
            "details": (
                f"'{self.strategy.name}' reaction delay elapsed "
                f"\n\t\t\t\t  new congestion: {congestion_summary}; "
                f"\t  new bottleneck={self.bottleneck}; "
                f"\n\t\t\t\t  new allocations: \n {allocation_summary}"
            ),
        })


    def _handle_mrecn_activation(self, time: float, shock_index: int, generation: int, shock) -> None:
        if generation != self.mitigation_generations[shock_index]:
            return

        self.mitigation_manager.activate(shock_index, shock)

        domains = self.mitigation.affected_domains(shock)
        factor = self.mitigation.reduction_factor(shock)

        self.log.append({
            "time": time,
            "event": LogType.MRECN_ACTIVATION.value,
            "details": (
                f"MR-ECN activated for shock {shock_index}: "
                f"slice '{shock.slice_name}', "
                f"multiplier={factor:.2f} in domains {domains}"
            ),
        })


    def _handle_mrecn_clearance(self, time: float, shock_index: int, generation: int, shock) -> None:
        if generation != self.mitigation_generations[shock_index]:
            return

        was_active = self.mitigation_manager.clear(shock_index)

        self.log.append({
            "time": time,
            "event": LogType.MRECN_CLEARANCE.value,
            "details": (
                f"MR-ECN clearance for shock {shock_index}: "
                f"slice '{shock.slice_name}', "
                f"adjustment {'removed' if was_active else 'was not active'}"
            ),
        })


    def run(self) -> dict:
        while self.events:
            time, priority, _, event_type, payload = heappop(self.events)
            if time > self.end_time:
                break

            self._integrate_until(time)

            try:
                event_type = EventType(event_type)
            except ValueError as exc:
                raise ValueError(
                    f"Unknown event type {event_type!r} at time {time}."
                ) from exc

            shock_index = payload.get("shock_index")
            shock = (
                self.shocks[shock_index - 1]
                if shock_index is not None
                else None
            )

            if event_type is EventType.SHOCK:
                self._handle_shock(time, shock_index, shock)
            elif event_type is EventType.SHOCK_RECOVERY:
                self._handle_shock_recovery(time, shock_index, shock)
            elif event_type is EventType.REACTION_COMPLETE:
                self._handle_reaction_complete(time, payload.get("generation"))
            elif event_type is EventType.MRECN_ACTIVATION:
                self._handle_mrecn_activation(time, shock_index, payload.get("generation"), shock)
            elif event_type is EventType.MRECN_CLEARANCE:
                self._handle_mrecn_clearance(time, shock_index, payload.get("generation"), shock)
            else:
                raise NotImplementedError(
                    f"No handler implemented for event type {event_type!r}."
                )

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
            "per_slice_max_qos_loss": dict(self.max_qos_loss),
            "maximum_qos_loss": max(self.max_qos_loss.values(), default=0.0),
            "event_log": self.log,
            "reaction_delays": dict(self.reaction_times),
            "end_time": self.end_time,
        }

    def _update_availability(self, slice_name: str, domain: str) -> None:
        active = self.active_shocks.get((slice_name, domain), {})
        self.available_fraction[slice_name][domain] = (
            min(active.values()) if active else 1.0
        )
