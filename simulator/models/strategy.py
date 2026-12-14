import math
from dataclasses import dataclass, field
from models.allocation import AllocationPolicy, MaxMinFairPolicy

from .config import DOMAINS

@dataclass(frozen=True)
class Strategy:
    name: str
    tau: float
    delta: float
    p: int = 3
    allocation_policy: AllocationPolicy = field(
        default_factory=MaxMinFairPolicy
    )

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

        if not isinstance(self.allocation_policy, AllocationPolicy):
            raise TypeError(
                "allocation_policy must be an instance of AllocationPolicy; "
                f"got {type(self.allocation_policy).__name__}."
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

        # 2. Identify the bottleneck (return none if no domain is congested)
        bottleneck = max(congestion, key=congestion.get) if any(v > 1 for v in congestion.values()) else 'none'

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
        return self.allocation_policy.allocate(
            slices=slices,
            availability=availability,
            bottleneck=bottleneck,
        )


@dataclass(frozen=True)
class CentralizedStrategy(Strategy):
    def reaction_delay(self) -> float:
        return 2 * self.tau + self.delta

    #def allocate(self, slices, availability):
    #    raise NotImplementedError