from dataclasses import dataclass
from typing import Dict

DOMAINS = ("radio", "network", "compute")

RESOURCES = {
    "radio": "RB",
    "network": "BW",
    "compute": "vCPU",
}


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