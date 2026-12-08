"""ADR-0037 lab-only native firewall observation contract, no host changes."""
import json
from dataclasses import dataclass


@dataclass(frozen=True)
class Observation:
    source: str
    state: str
    reason: str


MAX_BYTES = 1024 * 1024


def _unique(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError('duplicate JSON member')
        result[key] = value
    return result


def _decode(raw):
    if not isinstance(raw, bytes) or len(raw) > MAX_BYTES:
        raise ValueError('invalid snapshot size')
    return json.loads(raw.decode('utf-8'), object_pairs_hook=_unique)


def linux_nft_input_defaults(raw):
    """Only assesses nftables input base-chain default policies, not reachability."""
    source = 'linux-nft-input-defaults'
    try:
        data = _decode(raw)
        if not isinstance(data, dict) or not isinstance(data.get('nftables'), list):
            raise ValueError('missing ruleset')
        families = {'ip': [], 'ip6': []}
        seen = set()
        for entry in data['nftables']:
            if not isinstance(entry, dict) or len(entry) != 1:
                raise ValueError('malformed entry')
            if 'chain' not in entry:
                continue
            chain = entry['chain']
            if not isinstance(chain, dict):
                raise ValueError('malformed chain')
            if chain.get('hook') != 'input' or chain.get('family') not in ('ip', 'ip6', 'inet'):
                continue
            if chain.get('type') != 'filter' or chain.get('policy') not in ('accept', 'drop'):
                raise ValueError('unsupported input chain')
            if any(not isinstance(chain.get(k), str) or not chain[k] for k in ('table', 'name')):
                raise ValueError('missing chain identity')
            identity = (chain['family'], chain['table'], chain['name'])
            if identity in seen:
                raise ValueError('duplicate chain')
            seen.add(identity)
            for family in families:
                if chain['family'] in (family, 'inet'):
                    families[family].append(chain['policy'])
        if not all(families.values()):
            return Observation(source, 'unknown', 'missing IPv4 or IPv6 input-chain evidence')
        if any('accept' in values for values in families.values()):
            return Observation(source, 'differs', 'at least one observed input default is accept')
        return Observation(source, 'matches', 'observed IPv4 and IPv6 input defaults are drop')
    except (ValueError, TypeError, RecursionError):
        return Observation(source, 'unknown', 'invalid or unsupported snapshot')


def windows_profile_defaults(raw):
    """Accept a collector-normalized ActiveStore projection, not arbitrary PS output."""
    source = 'windows-active-store-profile-defaults'
    try:
        profiles = _decode(raw)
        if not isinstance(profiles, list):
            raise ValueError('expected profiles')
        seen = set()
        differs = False
        for profile in profiles:
            if not isinstance(profile, dict) or set(profile) != {'name', 'enabled', 'default_inbound'}:
                raise ValueError('unexpected profile fields')
            name = profile['name']
            if name not in ('Domain', 'Private', 'Public') or name in seen:
                raise ValueError('unknown or duplicate profile')
            if type(profile['enabled']) is not bool or profile['default_inbound'] not in ('Block', 'Allow'):
                raise ValueError('unresolved effective settings')
            seen.add(name)
            differs |= not profile['enabled'] or profile['default_inbound'] != 'Block'
        if len(seen) != 3:
            return Observation(source, 'unknown', 'incomplete profile evidence')
        return Observation(source, 'differs' if differs else 'matches',
                           'observed profile defaults differ' if differs else 'all three profiles enabled with inbound block defaults')
    except (ValueError, TypeError, RecursionError):
        return Observation(source, 'unknown', 'invalid or unsupported snapshot')


def macos_application_firewall(raw):
    """Accept a collector-normalized application firewall state only."""
    source = 'macos-application-firewall'
    try:
        data = _decode(raw)
        if not isinstance(data, dict) or set(data) != {'enabled'} or type(data['enabled']) is not bool:
            raise ValueError('unresolved application firewall state')
        return Observation(source, 'matches' if data['enabled'] else 'differs',
                           'application firewall enabled' if data['enabled'] else 'application firewall disabled')
    except (ValueError, TypeError, RecursionError):
        return Observation(source, 'unknown', 'invalid or unsupported snapshot')
