from abc import ABC, abstractmethod
from dataclasses import dataclass
import math

from models.config import DOMAINS, Shock


class MitigationPolicy(ABC):
    """Interface for temporary mitigation policies."""

    @property
    @abstractmethod
    def enabled(self) -> bool:
        pass

    @abstractmethod
    def activation_delay(self) -> float:
        pass

    @abstractmethod
    def reduction_factor(self, shock: Shock) -> float:
        """Return the allocation multiplier applied by this mitigation."""
        pass

    @abstractmethod
    def affected_domains(self, shock: Shock) -> tuple[str, ...]:
        """Return the domains where the mitigation changes allocation."""
        pass


@dataclass(frozen=True)
class NoMitigation(MitigationPolicy):
    """Disables mitigation and leaves normal allocation unchanged."""

    @property
    def enabled(self) -> bool:
        return False

    def activation_delay(self) -> float:
        return 0.0

    def reduction_factor(self, shock: Shock) -> float:
        return 1.0

    def affected_domains(self, shock: Shock) -> tuple[str, ...]:
        return ()


@dataclass(frozen=True)
class MRECN(MitigationPolicy):
    """MR-ECN: temporarily reduces allocation in non-shocked domains."""

    tau_e: float = 1.0

    def __post_init__(self):
        if not math.isfinite(self.tau_e) or self.tau_e < 0:
            raise ValueError("tau_e must be finite and non-negative.")

    @property
    def enabled(self) -> bool:
        return True

    def activation_delay(self) -> float:
        return self.tau_e

    def reduction_factor(self, shock: Shock) -> float:
        return shock.capacity_fraction

    def affected_domains(self, shock: Shock) -> tuple[str, ...]:
        return tuple(
            domain for domain in DOMAINS
            if domain != shock.domain
        )