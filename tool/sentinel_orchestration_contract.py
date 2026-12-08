"""ADR-0037 lab orchestration planner; no authorization or dispatch."""
from dataclasses import dataclass
from graphlib import TopologicalSorter, CycleError

CAPABILITIES = frozenset({'host_firewall', 'disk_encryption', 'endpoint_protection',
                          'security_patch', 'backup_protection', 'certificate_management',
                          'dns_filtering', 'endpoint_containment'})


@dataclass(frozen=True)
class Step:
    id: str
    tenant: str
    asset: str
    enrollment: str
    version: int
    capability: str
    revision: str
    depends_on: tuple[str, ...] = ()


@dataclass(frozen=True)
class Asset:
    tenant: str
    asset: str
    enrollment: str
    version: int
    supported: frozenset[str]
    busy: bool = False


@dataclass(frozen=True)
class Evidence:
    step: Step
    observed: int
    independently_verified: bool


def plan(tenant, steps, inventory, evidence, now, *, paused=False):
    """Return a deterministic wave of candidates, not permission to execute.

    Inventory and evidence are synthetic trusted inputs. Each candidate must
    still pass the independent authorization, admission and adapter gates.
    """
    if not isinstance(tenant, str) or not tenant or type(now) is not int or now < 0:
        raise ValueError('invalid context')
    steps = tuple(steps)
    by_id = {s.id: s for s in steps}
    if len(by_id) != len(steps):
        raise ValueError('duplicate step identity')
    if any(s.tenant != tenant or s.capability not in CAPABILITIES or
           type(s.version) is not int or s.version < 1 or
           any(not isinstance(v, str) or not v.strip() for v in
               (s.id, s.asset, s.enrollment, s.revision)) for s in steps):
        raise ValueError('invalid or foreign step')
    # One desired revision per capability on a stable asset per plan.
    controls = {(s.asset, s.capability) for s in steps}
    if len(controls) != len(steps):
        raise ValueError('conflicting desired control')
    if any(len(set(s.depends_on)) != len(s.depends_on) or
           any(d not in by_id for d in s.depends_on) for s in steps):
        raise ValueError('invalid dependency')
    try:
        ordered = tuple(TopologicalSorter({s.id: s.depends_on for s in steps}).static_order())
    except CycleError as error:
        raise ValueError('cyclic dependency') from error
    inventory = tuple(inventory)
    assets = {a.asset: a for a in inventory}
    if len(assets) != len(inventory) or any(a.tenant != tenant for a in inventory):
        raise ValueError('ambiguous or foreign inventory')
    observations = {}
    for e in evidence:
        if e.step.tenant != tenant or by_id.get(e.step.id) != e.step:
            raise ValueError('misbound evidence')
        if e.step.id in observations or type(e.observed) is not int or e.observed < 0 or e.observed > now:
            raise ValueError('ambiguous evidence or clock')
        observations[e.step.id] = e

    def current(s):
        a = assets.get(s.asset)
        return (a is not None and a.enrollment == s.enrollment and a.version == s.version
                and s.capability in a.supported)

    # Only exact, fresh verification can satisfy a prerequisite. A busy
    # asset is not trusted as a prerequisite while its outcome is unresolved.
    verified = set()
    for step_id in ordered:
        s = by_id[step_id]
        e = observations.get(step_id)
        if (current(s) and not assets[s.asset].busy and e is not None
                and e.independently_verified is True and now-e.observed <= 60
                and set(s.depends_on) <= verified):
            verified.add(step_id)
    wave, reserved = [], set()
    if paused:
        return ()
    for s in sorted(steps, key=lambda step: step.id):
        if (not current(s) or assets[s.asset].busy or s.id in verified
                or not set(s.depends_on) <= verified or s.asset in reserved):
            continue
        wave.append(s.id)
        reserved.add(s.asset)
    return tuple(wave)
