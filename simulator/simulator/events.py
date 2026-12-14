from enum import Enum

class EventType(str, Enum):
    SHOCK = "shock"
    SHOCK_RECOVERY = "shock_recovery"
    REACTION_COMPLETE = "reaction_complete"
    MRECN_ACTIVATION = "mrecn_activation"
    MRECN_CLEARANCE = "mrecn_clearance"


class LogType(str, Enum):
    INITIAL_ALLOCATION = "initial_allocation"
    RESOURCE_SHOCK = "resource_shock"
    SHOCK_RECOVERY = "shock_recovery"
    REALLOCATION = "reallocation"
    MRECN_ACTIVATION = "mrecn_activation"
    MRECN_CLEARANCE = "mrecn_clearance"