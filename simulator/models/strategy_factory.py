
from models.strategy import Strategy, CentralizedStrategy
from models.allocation_factory import build_allocation_policy


STRATEGIES = {
    "centralized": CentralizedStrategy,
}


def build_strategy(
    strategy_type: str = "centralized",
    name: str = "centralized",
    tau: float = 1.0,
    delta: float = 2.0,
    p: int = 3,
    allocation_policy: str = "max_min",
) -> Strategy:
    """Create a strategy and its allocation policy from string identifiers."""

    try:
        strategy_class = STRATEGIES[strategy_type]
    except KeyError:
        available = ", ".join(sorted(STRATEGIES))
        raise TypeError(
            f"Unknown strategy '{strategy_type}'. "
            f"Available strategies: {available}"
        ) from None

    policy = build_allocation_policy(allocation_policy)

    return strategy_class(
        name=name,
        tau=tau,
        delta=delta,
        p=p,
        allocation_policy=policy,
    )
