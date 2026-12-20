"""Disposable Sentinel dispatcher transport primitives.

This module is laboratory transport code only. The shared dispatch secret
authenticates an internal dispatcher service caller; it is not device identity,
customer authorization, execution permission or production transport. The
returned signed work package must still be scope/device-bound, cryptographically
verified and consumed through the agent's durable first-begin replay journal.
"""

import json
import urllib.error
import urllib.request

from sentinel_agent_lab import COMMAND_FIELDS, COMMAND_WORK_FIELDS

MAX_DISPATCH_RESPONSE_BYTES = 96 * 1024
MAX_EXECUTION_RESPONSE_BYTES = 1024
RESPONSE_FIELDS = ('status', 'command_id', 'work')
EXECUTION_RESPONSE_FIELDS = ('status', 'command_id')


class NoRedirect(urllib.request.HTTPRedirectHandler):
    """Never follow a redirect while carrying an internal service credential."""

    def redirect_request(self, _req, _fp, _code, _msg, _headers, _newurl):
        return None


def parse_dispatch_response(raw, organization, command):
    """Return the exact work object from one verified response, or None."""
    if len(raw) > MAX_DISPATCH_RESPONSE_BYTES:
        return None
    try:
        response = json.loads(raw.decode('utf-8'))
    except (UnicodeDecodeError, json.JSONDecodeError):
        return None
    if (not isinstance(response, dict) or len(response) != len(RESPONSE_FIELDS)
            or any(field not in response for field in RESPONSE_FIELDS)):
        return None
    if (response['status'] != 'verified_at_recheck'
            or response['command_id'] != command):
        return None
    work = response['work']
    if (not isinstance(work, dict) or len(work) != len(COMMAND_WORK_FIELDS)
            or any(field not in work for field in COMMAND_WORK_FIELDS)):
        return None
    envelope = work['envelope']
    if (not isinstance(envelope, dict) or len(envelope) != len(COMMAND_FIELDS)
            or any(field not in envelope for field in COMMAND_FIELDS)
            or envelope.get('tenant_id') != organization
            or envelope.get('command_id') != command):
        return None
    return work


def fetch_verified_work(url, secret, organization, command, timeout=10):
    """Fetch one exact verified work package through the disposable edge transport.

    Any transport, refusal, redirect, malformed, oversized or cross-bound response
    returns None. This function never executes the package and never treats the
    recheck evidence as authority at a later execution instant.
    """
    body = json.dumps({
        'organization_id': organization,
        'command_id': command,
    }, separators=(',', ':')).encode('utf-8')
    request = urllib.request.Request(
        url,
        data=body,
        method='POST',
        headers={
            'content-type': 'application/json',
            'x-sentinel-dispatch-secret': secret,
        },
    )
    opener = urllib.request.build_opener(NoRedirect())
    try:
        with opener.open(request, timeout=timeout) as response:
            if response.status != 200:
                return None
            raw = response.read(MAX_DISPATCH_RESPONSE_BYTES + 1)
    except (OSError, urllib.error.URLError, urllib.error.HTTPError):
        return None
    return parse_dispatch_response(raw, organization, command)


def parse_execution_recheck_response(raw, command):
    """Return True only for the exact ready-at-recheck execution answer."""
    if len(raw) > MAX_EXECUTION_RESPONSE_BYTES:
        return False
    try:
        response = json.loads(raw.decode('utf-8'))
    except (UnicodeDecodeError, json.JSONDecodeError):
        return False
    return (isinstance(response, dict)
            and len(response) == len(EXECUTION_RESPONSE_FIELDS)
            and all(field in response for field in EXECUTION_RESPONSE_FIELDS)
            and response['status'] == 'ready_at_recheck'
            and response['command_id'] == command)


def recheck_execution_authorization(url, secret, organization, command, timeout=10):
    """Recheck current authority for one already transported command.

    This separate disposable execution-channel call never claims the command and
    never carries parameters or signed work. True means only that the database
    authority chain was current at the serialized recheck instant immediately
    before the caller acts; it is not network dispatch, execution or authority
    at any later instant.
    """
    body = json.dumps({
        'organization_id': organization,
        'command_id': command,
    }, separators=(',', ':')).encode('utf-8')
    request = urllib.request.Request(
        url,
        data=body,
        method='POST',
        headers={
            'content-type': 'application/json',
            'x-sentinel-execution-secret': secret,
        },
    )
    opener = urllib.request.build_opener(NoRedirect())
    try:
        with opener.open(request, timeout=timeout) as response:
            if response.status != 200:
                return False
            raw = response.read(MAX_EXECUTION_RESPONSE_BYTES + 1)
    except (OSError, urllib.error.URLError, urllib.error.HTTPError):
        return False
    return parse_execution_recheck_response(raw, command)
