
from abc import ABC, abstractmethod
from typing import Dict, Iterable

from models.config import SliceSpec


DOMAINS = ("radio", "network", "compute")


class AllocationPolicy(ABC):
    """Interface for interchangeable allocation algorithms."""

    @abstractmethod
    def allocate(
        self,
        slices: Iterable[SliceSpec],
        availability: Dict[str, float],
        bottleneck: str,
    ) -> Dict[str, Dict[str, float]]:
        """Return resource allocations indexed by slice and domain."""
        raise NotImplementedError


class MaxMinFairPolicy(AllocationPolicy):
    """
    Max-min fair allocation in the bottleneck domain.

    The resulting per-slice service fractions are applied to every
    domain to preserve coupled, per-slice service levels.
    """

    def allocate(self, slices, availability, bottleneck):
        slices = list(slices)
        demands = {
            s.name: float(s.demand[bottleneck])
            for s in slices
        }

        capacity = availability[bottleneck]
        total_demand = sum(demands.values())

        # If demand fits, allocate each slice's full demand.
        if total_demand <= capacity:
            return {
                s.name: {
                    d: float(s.demand[d])
                    for d in DOMAINS
                }
                for s in slices
            }

        # Water-filling: equal absolute allocation, capped at demand.
        bottleneck_allocations = {
            name: 0.0 for name in demands
        }
        active = [
            name for name, demand in demands.items()
            if demand > 0
        ]
        remaining_capacity = capacity

        while active:
            share = remaining_capacity / len(active)

            satisfied = [
                name for name in active
                if demands[name] <= share
            ]

            if not satisfied:
                for name in active:
                    bottleneck_allocations[name] = share
                break

            for name in satisfied:
                bottleneck_allocations[name] = demands[name]
                remaining_capacity -= demands[name]
                active.remove(name)

        # Convert bottleneck allocations to per-slice service fractions.
        fractions = {}
        for name, demand in demands.items():
            if demand > 0:
                fractions[name] = bottleneck_allocations[name] / demand
            else:
                # No bottleneck-domain demand means no constraint on
                # this slice's fraction from that domain alone.
                fractions[name] = 1.0

        # Apply each slice's fraction consistently across all domains.
        allocations = {
            s.name: {
                d: float(s.demand[d]) * fractions[s.name]
                for d in DOMAINS
            }
            for s in slices
        }

        # Safety guard: coupled allocations must not exceed any domain's
        # capacity, even if the demand profiles differ between domains.
        scale = 1.0

        for domain in DOMAINS:
            total_allocated = sum(
                allocations[s.name][domain]
                for s in slices
            )
            domain_capacity = availability[domain]

            if total_allocated > domain_capacity and total_allocated > 0:
                scale = min(scale, domain_capacity / total_allocated)

        if scale < 1.0:
            for slice_allocations in allocations.values():
                for domain in DOMAINS:
                    slice_allocations[domain] *= scale

        return allocations



class MoodValuePolicy(AllocationPolicy):
    """Allocation policy based on a shared mood value."""

    @property
    def name(self) -> str:
        return "Mood Value"

    def allocate(self, slices, availability, bottleneck):
        slices = list(slices)
        capacity = float(availability[bottleneck])

        demands = {
            s.name: float(s.demand[bottleneck])
            for s in slices
        }

        total_demand = sum(demands.values())

        # No congestion: satisfy all demand.
        if total_demand <= capacity:
            return {
                s.name: {
                    d: float(s.demand[d])
                    for d in DOMAINS
                }
                for s in slices
            }

        # A zero-capacity bottleneck provides no service.
        if capacity == 0:
            return {
                s.name: {d: 0.0 for d in DOMAINS}
                for s in slices
            }

        # Calculate feasible lower and upper allocation bounds.
        min_alloc = {}
        max_alloc = {}

        for name, demand in demands.items():
            other_demand = total_demand - demand

            min_alloc[name] = max(
                0.0,
                capacity - other_demand,
            )
            max_alloc[name] = min(
                demand,
                capacity,
            )

        sum_min = sum(min_alloc.values())
        sum_max = sum(max_alloc.values())

        A = capacity - sum_min
        B = sum_max - sum_min

        mood = A / B if B > 0 else 0.0

        # Allocate in the bottleneck domain.
        bottleneck_alloc = {
            name: min_alloc[name]
            + mood * (max_alloc[name] - min_alloc[name])
            for name in demands
        }

        # Translate bottleneck allocations into per-slice
        # service fractions and apply them to every domain.
        fractions = {
            name: (
                bottleneck_alloc[name] / demand
                if demand > 0
                else 1.0
            )
            for name, demand in demands.items()
        }

        return {
            s.name: {
                d: float(s.demand[d]) * fractions[s.name]
                for d in DOMAINS
            }
            for s in slices
        }
