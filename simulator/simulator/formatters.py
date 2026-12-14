from collections.abc import Mapping

from models.config import RESOURCES


def format_allocations(
    allocations: Mapping,
    *,
    item_prefix: str = "\t\t\t\t  ",
    item_separator: str = ";\n",
) -> str:
    return item_separator.join(
        f"{item_prefix}{slice_name}: "
        + ", ".join(
            f"{domain}={amount:.2f} {RESOURCES[domain]}"
            for domain, amount in domain_allocations.items()
        )
        for slice_name, domain_allocations in allocations.items()
    )


def format_congestion(congestion: Mapping) -> str:
    return ", ".join(
        f"{domain}={value:.4f}"
        for domain, value in congestion.items()
    )