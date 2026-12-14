from typing import Dict, Tuple

from models.config import Shock
from models.mitigation import MitigationPolicy


class MitigationManager:
    """Tracks temporary allocation adjustments created by mitigation policies."""

    def __init__(self, policy: MitigationPolicy):
        self.policy = policy

        # Each entry represents one shock's active mitigation:
        # shock_index -> (slice_name, {domain: reduction_factor})
        self.active_adjustments: Dict[
            int, Tuple[str, Dict[str, float]]
        ] = {}

    def activate(self, shock_index: int, shock: Shock) -> None:
        """Activate the mitigation adjustment associated with a shock."""

        if not self.policy.enabled:
            return

        if shock_index in self.active_adjustments:
            raise ValueError(
                f"Mitigation for shock {shock_index} is already active."
            )

        factor = self.policy.reduction_factor(shock)

        if not 0.0 <= factor <= 1.0:
            raise ValueError(
                f"Invalid mitigation reduction factor: {factor}"
            )

        adjustments = {
            domain: factor
            for domain in self.policy.affected_domains(shock)
        }

        self.active_adjustments[shock_index] = (
            shock.slice_name,
            adjustments,
        )

    def clear(self, shock_index: int) -> bool:
        """
        Clear one shock's mitigation adjustment.

        Returns True if an active adjustment was removed,
        otherwise False.
        """
        return self.active_adjustments.pop(shock_index, None) is not None

    def clear_all(self) -> None:
        """Clear every active mitigation adjustment."""
        self.active_adjustments.clear()

    def effective_multiplier(
        self,
        slice_name: str,
        domain: str,
    ) -> float:
        """
        Return the combined mitigation multiplier for a slice and domain.

        Overlapping adjustments use the minimum active factor,
        rather than multiplying the factors together.
        """
        factors = [
            adjustments[domain]
            for affected_slice, adjustments
            in self.active_adjustments.values()
            if affected_slice == slice_name and domain in adjustments
        ]

        return min(factors, default=1.0)