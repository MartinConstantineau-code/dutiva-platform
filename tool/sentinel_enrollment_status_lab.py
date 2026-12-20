"""Disposable Sentinel enrollment-status polling transport primitives.

Status polling is read-only control reconciliation. Each poll signs a fresh
proof identity; replayed identities are refused rather than replaying stale
snapshots. This module is not a daemon, production transport, deployment or
execution authority.
"""

import json
import urllib.error
import urllib.request
import uuid

from sentinel_agent_lab import (
    DeviceKey,
    MAX_SAFE_INTEGER,
    UUID,
    valid_status_proof,
    valid_timestamp_text,
)
from sentinel_renewal_lab import (
    NoRedirect,
    renewal_scheduler_lock,
    validate_renewal_endpoint_url,
)

MAX_STATUS_RESPONSE_BYTES = 2048
STATUS_RESPONSE_FIELDS = (
    'status', 'status_id', 'enrollment_state', 'organization_state', 'asset_state',
    'enrolled_through',
)
ENROLLMENT_STATES = frozenset(('active', 'expired', 'revoked'))
ORGANIZATION_STATES = frozenset(('active', 'deletion_requested'))
ASSET_STATES = frozenset(('active', 'archived', 'unsupported'))


def _positive_seconds(value, name, maximum=MAX_SAFE_INTEGER):
    if type(value) is not int or not 1 <= value <= maximum:
        raise ValueError(f'invalid {name}')
    return value


def valid_status_outcome(outcome, status_id):
    """Return True only for the exact scoped status response shape."""
    if (not isinstance(outcome, dict) or len(outcome) != len(STATUS_RESPONSE_FIELDS)
            or any(field not in outcome for field in STATUS_RESPONSE_FIELDS)):
        return False
    return (
        outcome['status'] == 'enrollment_status'
        and outcome['status_id'] == status_id
        and outcome['enrollment_state'] in ENROLLMENT_STATES
        and outcome['organization_state'] in ORGANIZATION_STATES
        and outcome['asset_state'] in ASSET_STATES
        and valid_timestamp_text(outcome['enrolled_through'])
    )


def parse_status_response(raw, status_id):
    """Return the exact enrollment-status object, or None for any deviation."""
    if len(raw) > MAX_STATUS_RESPONSE_BYTES:
        return None
    try:
        response = json.loads(raw.decode('utf-8'))
    except (UnicodeDecodeError, json.JSONDecodeError):
        return None
    if not valid_status_outcome(response, status_id):
        return None
    return response


def submit_enrollment_status_proof(url, proof, timeout=10):
    """Post one fresh status proof through the disposable edge transport.

    Any transport failure, refusal, replay, redirect, malformed, oversized or
    conflicting response returns None. Because status polling is read-only,
    the caller may sign a fresh proof identity rather than reconcile a mutation.
    """
    if not valid_status_proof(proof):
        raise ValueError('invalid enrollment status proof')
    url = validate_renewal_endpoint_url(url)
    body = json.dumps(proof, sort_keys=True, separators=(',', ':')).encode('utf-8')
    request = urllib.request.Request(
        url,
        data=body,
        method='POST',
        headers={'content-type': 'application/json'},
    )
    opener = urllib.request.build_opener(NoRedirect())
    try:
        with opener.open(request, timeout=timeout) as response:
            if response.status != 200:
                return None
            raw = response.read(MAX_STATUS_RESPONSE_BYTES + 1)
    except (OSError, urllib.error.URLError):
        return None
    return parse_status_response(raw, proof['envelope']['status_id'])


def validate_enrollment_status_poll_inputs(
    submit,
    now,
    proof_lifetime_seconds,
    status_id_factory,
):
    """Return the exact identity factory after validating poll inputs."""
    if not callable(submit):
        raise ValueError('invalid enrollment status transport')
    _positive_seconds(now, 'enrollment status clock')
    _positive_seconds(proof_lifetime_seconds, 'enrollment status proof lifetime', 300)
    if status_id_factory is None:
        status_id_factory = uuid.uuid4
    if not callable(status_id_factory):
        raise ValueError('invalid enrollment status identity factory')
    return status_id_factory


def _run_enrollment_status_poll_locked(
    directory,
    submit,
    now,
    proof_lifetime_seconds,
    status_id_factory,
):
    """Run one validated status poll while the lifecycle lock is held."""
    schedule = DeviceKey.enrollment_schedule(directory)
    if schedule is None:
        return {'status': 'unenrolled'}
    status = str(status_id_factory())
    if not UUID.fullmatch(status):
        raise ValueError('invalid enrollment status identity')
    key = DeviceKey.load_or_create(directory)
    proof = key.enrollment_status_proof(
        status,
        schedule['tenant_id'],
        schedule['asset_id'],
        schedule['enrollment_id'],
        str(now),
        str(now + proof_lifetime_seconds),
    )
    outcome = submit(proof)
    if outcome is None:
        return {'status': 'transport_failed', 'status_id': status}
    if not valid_status_outcome(outcome, status):
        return {'status': 'invalid_status', 'status_id': status}
    if (outcome['enrollment_state'] == 'active'
            and outcome['organization_state'] == 'active'
            and outcome['asset_state'] == 'active'):
        DeviceKey.record_enrollment_schedule(directory, schedule['tenant_id'], schedule['asset_id'], {
            'status': 'enrolled',
            'enrollment_id': schedule['enrollment_id'],
            'enrolled_through': outcome['enrolled_through'],
        })
    return dict(outcome)


def run_enrollment_status_poll(
    directory,
    submit,
    now,
    proof_lifetime_seconds=240,
    status_id_factory=None,
):
    """Sign and submit one fresh read-only enrollment-status poll.

    A missing local enrollment reports `unenrolled`. `transport_failed` covers
    refusal, replay, network failure and malformed transport: none proves a
    server state, so the caller may retry later with a new proof identity. A
    syntactically returned but conflicting/malformed outcome reports
    `invalid_status`. Successful active responses reconcile the server-approved
    expiry into the same monotonic local schedule record used by renewal; older
    or duplicate timestamps cannot move it backwards. Terminal or unavailable
    control states are returned without inventing a local deletion, recovery,
    remediation or service-stop policy. The complete poll is serialized with
    renewal scheduler state in this trusted private laboratory directory.
    """
    status_id_factory = validate_enrollment_status_poll_inputs(
        submit, now, proof_lifetime_seconds, status_id_factory)
    with renewal_scheduler_lock(directory):
        return _run_enrollment_status_poll_locked(
            directory, submit, now, proof_lifetime_seconds, status_id_factory)
