
from models.allocation import (
    AllocationPolicy,
    MaxMinFairPolicy,
    MoodValuePolicy
)


ALLOCATION_POLICIES = {
    "max_min": MaxMinFairPolicy,
    "mood": MoodValuePolicy,
}


def build_allocation_policy(name: str = "max_min") -> AllocationPolicy:
    """Create an allocation policy from its registered name."""
    try:
        policy_class = ALLOCATION_POLICIES[name]
    except KeyError:
        available = ", ".join(sorted(ALLOCATION_POLICIES))
        raise ValueError(
            f"Unknown allocation policy '{name}'. "
            f"Available policies: {available}"
        ) from None

    return policy_class()
