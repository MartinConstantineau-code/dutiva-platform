"""Disposable Sentinel enrollment-renewal scheduling and transport primitives.

The scheduler is a deterministic laboratory step, not an installable service,
production timer, deployment transport or execution authority. It keeps the
exact durable retry proof authoritative after a lost response: transport
failure never creates a second renewal identity for the same pending attempt.
"""

import json
import os
import urllib.error
import urllib.parse
import urllib.request
import uuid

from sentinel_agent_lab import (
    DeviceKey,
    private_file,
    require_private_directory,
    MAX_SAFE_INTEGER,
    UUID,
    timestamp_datetime,
    valid_enrollment_schedule,
    valid_renewal_proof,
    valid_timestamp_text,
)

MAX_RENEWAL_RESPONSE_BYTES = 2048
RENEWAL_RESPONSE_FIELDS = ('status', 'renewal_id', 'renewed_through')


class _RenewalSchedulerLock:
    """Serialize complete scheduler steps in one trusted private lab directory."""

    def __init__(self, directory):
        self.directory = directory
        self.fd = None

    def __enter__(self):
        self.fd = private_file(
            self.directory / 'device-ed25519.renewal-scheduler.lock', os.O_CREAT | os.O_RDWR)
        import fcntl
        fcntl.flock(self.fd, fcntl.LOCK_EX)
        return self

    def __exit__(self, _kind, _value, _traceback):
        os.close(self.fd)
        return False


def renewal_scheduler_lock(directory):
    """Serialize renewal/status reconciliation in one trusted private laboratory directory."""
    return _RenewalSchedulerLock(require_private_directory(directory))


class NoRedirect(urllib.request.HTTPRedirectHandler):
    """Never follow a redirect while carrying proof-bearing renewal traffic."""

    def redirect_request(self, _req, _fp, _code, _msg, _headers, _newurl):
        return None


def _positive_seconds(value, name, maximum=MAX_SAFE_INTEGER):
    if type(value) is not int or not 1 <= value <= maximum:
        raise ValueError(f'invalid {name}')
    return value


def renewal_due_state(schedule, now, renew_before_seconds):
    """Return `not_due`, `due` or `expired` for one validated local schedule."""
    if not valid_enrollment_schedule(schedule):
        raise ValueError('invalid enrollment schedule')
    _positive_seconds(now, 'renewal clock')
    _positive_seconds(renew_before_seconds, 'renewal lead time')
    through = timestamp_datetime(schedule['renewed_through']).timestamp()
    if now >= through:
        return 'expired'
    if now + renew_before_seconds >= through:
        return 'due'
    return 'not_due'


def run_renewal_scheduler_step(
    directory,
    submit,
    now,
    renew_before_seconds,
    proof_lifetime_seconds=240,
    renewal_id_factory=None,
):
    """Run one deterministic enrollment-renewal scheduler step.

    `submit` receives the exact proof object and returns the endpoint outcome,
    or None for transport failure/refusal. A pending same-scope proof is always
    retried before any new proof is considered, even when the local schedule no
    longer looks due; only exact acceptance evidence may clear it. An expired
    enrollment with no pending proof is reported truthfully and no proof the
    server must reject is invented.
    """
    if not callable(submit):
        raise ValueError('invalid renewal transport')
    _positive_seconds(now, 'renewal clock')
    _positive_seconds(renew_before_seconds, 'renewal lead time')
    _positive_seconds(proof_lifetime_seconds, 'renewal proof lifetime', 300)
    if renewal_id_factory is None:
        renewal_id_factory = uuid.uuid4
    if not callable(renewal_id_factory):
        raise ValueError('invalid renewal identity factory')
    with renewal_scheduler_lock(directory):
        return _run_renewal_scheduler_step_locked(
            directory, submit, now, renew_before_seconds,
            proof_lifetime_seconds, renewal_id_factory)


def _run_renewal_scheduler_step_locked(
    directory, submit, now, renew_before_seconds,
    proof_lifetime_seconds, renewal_id_factory,
):
    proof = None
    for _attempt in range(3):
        schedule = DeviceKey.enrollment_schedule(directory)
        if schedule is None:
            return {'status': 'unenrolled'}
        due = renewal_due_state(schedule, now, renew_before_seconds)
        proof = DeviceKey.pending_renewal_proof(directory)
        if proof is not None:
            envelope = proof['envelope']
            if (envelope['tenant_id'] != schedule['tenant_id']
                    or envelope['asset_id'] != schedule['asset_id']
                    or envelope['enrollment_id'] != schedule['enrollment_id']):
                return {'status': 'conflicting_state', 'renewal_id': envelope['renewal_id']}
            break
        if due != 'due':
            return {'status': due, 'renewed_through': schedule['renewed_through']}
        renewal = str(renewal_id_factory())
        if not UUID.fullmatch(renewal):
            raise ValueError('invalid renewal identity')
        try:
            proof = DeviceKey.prepare_scheduled_renewal(
                directory,
                renewal,
                schedule['tenant_id'],
                schedule['asset_id'],
                schedule['enrollment_id'],
                str(now),
                str(now + proof_lifetime_seconds),
                expected_schedule=schedule,
            )
            break
        except RuntimeError as error:
            if str(error) != 'stale enrollment schedule':
                raise
    else:
        raise RuntimeError('enrollment renewal schedule did not settle')

    renewal = proof['envelope']['renewal_id']
    outcome = submit(proof)
    if outcome is None:
        return {'status': 'pending', 'renewal_id': renewal}
    try:
        renewed_through = DeviceKey.commit_renewal(directory, outcome)
    except ValueError:
        return {'status': 'invalid_acceptance', 'renewal_id': renewal}
    return {
        'status': 'renewed',
        'renewal_id': renewal,
        'renewed_through': renewed_through,
    }


def validate_renewal_endpoint_url(url):
    """Return one exact HTTPS renewal endpoint, or loopback HTTP for the lab."""
    try:
        parsed = urllib.parse.urlsplit(url)
        # Accessing the port property rejects malformed or out-of-range ports.
        parsed.port
    except ValueError as error:
        raise ValueError('renewal endpoint URL is malformed') from error
    host = parsed.hostname or ''
    loopback = host == 'localhost' or host.endswith('.localhost') or host in {'127.0.0.1', '::1'}
    if parsed.username is not None or parsed.password is not None:
        raise ValueError('renewal endpoint URL must not carry credentials')
    if parsed.query or parsed.fragment:
        raise ValueError('renewal endpoint URL must not carry a query or fragment')
    if parsed.scheme == 'https' and host:
        return url
    if parsed.scheme == 'http' and loopback and host:
        return url
    raise ValueError('renewal endpoint must use HTTPS (loopback HTTP is test-only)')


def parse_renewal_response(raw, renewal):
    """Return the exact renewal acceptance object, or None for any deviation."""
    if len(raw) > MAX_RENEWAL_RESPONSE_BYTES:
        return None
    try:
        response = json.loads(raw.decode('utf-8'))
    except (UnicodeDecodeError, json.JSONDecodeError):
        return None
    if (not isinstance(response, dict) or len(response) != len(RENEWAL_RESPONSE_FIELDS)
            or any(field not in response for field in RENEWAL_RESPONSE_FIELDS)):
        return None
    if (response['status'] != 'renewed'
            or response['renewal_id'] != renewal
            or not valid_timestamp_text(response['renewed_through'])):
        return None
    return response


def submit_renewal_proof(url, proof, timeout=10):
    """Post one exact renewal proof through the disposable edge transport.

    Any transport failure, refusal, redirect, malformed, oversized or conflicting
    response returns None. The caller must keep its durable pending proof because
    None does not prove the server did not accept the submission.
    """
    if not valid_renewal_proof(proof):
        raise ValueError('invalid renewal proof')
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
            raw = response.read(MAX_RENEWAL_RESPONSE_BYTES + 1)
    except (OSError, urllib.error.URLError):
        return None
    return parse_renewal_response(raw, proof['envelope']['renewal_id'])
