from models.mitigation import NoMitigation, MRECN


MITIGATION_POLICIES = {
    "none": NoMitigation,
    "mrecn": MRECN,
}


def build_mitigation_policy(name: str, **kwargs):
    """
    Build a mitigation policy by name.

    Examples:
        build_mitigation_policy("none")
        build_mitigation_policy("mrecn", tau_e=1.0)
    """
    try:
        policy_class = MITIGATION_POLICIES[name]
    except KeyError:
        available = ", ".join(MITIGATION_POLICIES)
        raise ValueError(
            f"Unknown mitigation policy '{name}'. "
            f"Available policies: {available}"
        )

    return policy_class(**kwargs)