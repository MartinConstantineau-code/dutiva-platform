"""ADR-0037 local agent laboratory: discovery, key custody and run journal.

No production command execution, network transport or service installation.
POSIX private-directory journal, disposable device-key signing, crash-aware
rotation/renewal retry state, local renewal schedule input and signed-command
work-package verification/replay binding and local signer-trust pinning/revocation
only in this module; the separate
disposable Linux firewall laboratory performs confined kernel execution proof.
Production keychain custody and Windows storage are not implemented. A signed
receipt is a device-attributed report, never independent proof that a host
state changed.
"""
import datetime
import hashlib
import json
import os
import platform
import re
import shutil
import sqlite3
import stat
from contextlib import closing, contextmanager
from pathlib import Path

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives.asymmetric.ed25519 import (
    Ed25519PrivateKey, Ed25519PublicKey,
)
from cryptography.hazmat.primitives.asymmetric.mldsa import MLDSA65PrivateKey, MLDSA65PublicKey
from cryptography.hazmat.primitives.serialization import (
    Encoding, NoEncryption, PrivateFormat, PublicFormat,
)


IDENT = re.compile(r'[A-Za-z0-9_-]{1,128}\Z')
DIGEST = re.compile(r'[0-9a-f]{64}\Z')
TOOLS = {'Linux': ('nft', 'cryptsetup'), 'Windows': ('powershell.exe',),
         'Darwin': ('fdesetup', 'socketfilterfw')}


def discover():
    """Report tool presence, not executable trust, privileges or compatibility."""
    system = platform.system()
    return {'system': system, 'architecture': platform.machine(),
            'tools_present': {tool: shutil.which(tool) is not None
                              for tool in TOOLS.get(system, ())},
            'execution_enabled': False}


UUID = re.compile(r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\Z')
HEX64 = re.compile(r'[0-9a-f]{64}\Z')
HYBRID_SIGNER_KEY_HEX = re.compile(r'[0-9a-f]{3968}\Z')
HYBRID_KEY_HEX = re.compile(r'[0-9a-f]{3968}\Z')
HYBRID_SIGNATURE_HEX = re.compile(r'[0-9a-f]{6746}\Z')
KEY_DOMAIN = b'DUTIVA-SENTINEL-DEVICE-KEY-V2\n'
ENROLLMENT_DOMAIN = 'DUTIVA-SENTINEL-ENROLLMENT-V3'
RENEWAL_DOMAIN = 'DUTIVA-SENTINEL-ENROLLMENT-RENEWAL-V2'
STATUS_DOMAIN = 'DUTIVA-SENTINEL-ENROLLMENT-STATUS-V2'
STATUS_FIELDS = (
    'status_id', 'tenant_id', 'asset_id', 'enrollment_id', 'key_fingerprint',
    'issued_at', 'expires_at',
)
RENEWAL_FIELDS = (
    'renewal_id', 'tenant_id', 'asset_id', 'enrollment_id', 'key_fingerprint',
    'issued_at', 'expires_at',
)
ROTATION_DOMAIN = 'DUTIVA-SENTINEL-ENROLLMENT-ROTATION-V2'
ROTATION_FIELDS = (
    'rotation_id', 'tenant_id', 'asset_id', 'enrollment_id', 'invitation_id',
    'old_key_fingerprint', 'new_key_fingerprint', 'token_digest', 'issued_at',
    'expires_at',
)
RECEIPT_DOMAIN = 'DUTIVA-SENTINEL-RECEIPT-V2'
RECEIPT_FIELDS = (
    'receipt_id', 'tenant_id', 'command_id', 'asset_id', 'enrollment_id',
    'nonce', 'outcome', 'receipted_at',
)
RECEIPT_OUTCOMES = frozenset(('refused', 'succeeded', 'failed', 'partial', 'unknown'))
COMMAND_DOMAIN = 'DUTIVA-SENTINEL-COMMAND-V2'
COMMAND_FIELDS = (
    'key_id', 'command_id', 'tenant_id', 'asset_id', 'enrollment_id', 'actor_id',
    'grant_id', 'approval_id', 'capability', 'policy_version', 'parameters_sha256',
    'issued_at', 'expires_at',
)
COMMAND_UUID_FIELDS = frozenset((
    'command_id', 'tenant_id', 'asset_id', 'enrollment_id', 'actor_id', 'grant_id',
    'approval_id',
))
COMMAND_INTEGER_FIELDS = frozenset(('policy_version', 'issued_at', 'expires_at'))
COMMAND_CAPABILITIES = frozenset((
    'host_firewall', 'disk_encryption', 'endpoint_protection', 'security_patch',
    'backup_protection', 'certificate_management', 'dns_filtering',
    'endpoint_containment',
))
COMMAND_WORK_FIELDS = (
    'envelope', 'signature_hex', 'parameters_hex', 'device_public_key_hex',
    'device_key_fingerprint', 'signer_public_key_hex', 'signer_key_fingerprint',
)
MAX_PARAMETERS_BYTES = 32 * 1024
# Hybrid rotation state carries two composite keys and two composite signatures
# (about 22.5 kB as JSON); the cap stays an exact-shape abuse bound, not a quota.
MAX_ROTATION_STATE_BYTES = 64 * 1024
MAX_SAFE_INTEGER = 2**53 - 1
INTEGER = re.compile(r'[1-9][0-9]{0,14}\Z')
ROTATION_STATE_VERSION = 'DUTIVA-SENTINEL-ROTATION-STATE-V2'
TIMESTAMP_TZ = re.compile(
    r'[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}'
    r'(?:\.[0-9]{1,6})?(?:Z|[+-][0-9]{2}:[0-9]{2})\Z')
RENEWAL_STATE_VERSION = 'DUTIVA-SENTINEL-RENEWAL-STATE-V1'
RECEIPT_STATE_VERSION = 'DUTIVA-SENTINEL-RECEIPT-STATE-V1'
ENROLLMENT_SCHEDULE_VERSION = 'DUTIVA-SENTINEL-ENROLLMENT-SCHEDULE-V1'
SIGNER_TRUST_VERSION = 'DUTIVA-SENTINEL-SIGNER-TRUST-V2'
LEGACY_SIGNER_TRUST_VERSION = 'DUTIVA-SENTINEL-SIGNER-TRUST-V1'
MAX_ENROLLMENT_SCHEDULE_BYTES = 2048
# 16 hybrid signer pins (3968 hex key + fingerprint + JSON overhead each)
# need about 68 kB; the cap stays an exact-shape abuse bound, not a quota.
MAX_SIGNER_TRUST_BYTES = 131072
HEXEVEN = re.compile(r'(?:[0-9a-f]{2})*\Z')


def require_private_directory(directory):
    """Return a trusted private POSIX lab directory path or fail closed."""
    if os.name != 'posix':
        raise RuntimeError('POSIX lab only')
    directory = Path(directory)
    info = directory.lstat()
    if (not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid()
            or info.st_mode & 0o077):
        raise PermissionError('agent directory must be private and owned')
    return directory


def private_file(path, flags):
    """Open one owner-only regular file without following a final symlink."""
    fd = os.open(path, flags | os.O_NOFOLLOW, 0o600)
    try:
        info = os.fstat(fd)
        if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid()
                or info.st_nlink != 1 or info.st_mode & 0o077):
            raise PermissionError('agent file must be private and owned')
        return fd
    except Exception:
        os.close(fd)
        raise


@contextmanager
def private_lock(directory):
    """Serialize lifecycle operations in one trusted private lab directory."""
    fd = private_file(directory / 'agent.lock', os.O_CREAT | os.O_RDWR)
    try:
        import fcntl
        fcntl.flock(fd, fcntl.LOCK_EX)
        yield
    finally:
        os.close(fd)



def fsync_directory(directory):
    """Durably record one rename or unlink in the trusted private directory."""
    fd = os.open(directory, os.O_RDONLY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def write_private_atomic(path, data):
    """Write bytes owner-only and atomically replace one private lab file."""
    directory = path.parent
    temporary = directory / ('.' + path.name + '.' + os.urandom(12).hex())
    fd = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    try:
        with os.fdopen(fd, 'wb', closefd=True) as file:
            file.write(data)
            file.flush()
            os.fsync(file.fileno())
        os.replace(temporary, path)
        fsync_directory(directory)
    except Exception:
        temporary.unlink(missing_ok=True)
        raise



def clean_rotation_temporary_files(directory):
    """Remove orphaned rotation temp files while the directory lock is held."""
    prefix = '.device-ed25519.rotation.'
    removed = False
    for child in directory.iterdir():
        if not child.name.startswith(prefix):
            continue
        info = child.lstat()
        if not (stat.S_ISREG(info.st_mode) or stat.S_ISLNK(info.st_mode)):
            raise RuntimeError('unexpected rotation temporary object')
        child.unlink()
        removed = True
    if removed:
        fsync_directory(directory)


def clean_enrollment_temporary_files(directory):
    """Remove orphaned enrollment-schedule temp files while locked."""
    prefix = '.device-ed25519.enrollment.'
    removed = False
    for child in directory.iterdir():
        if not child.name.startswith(prefix):
            continue
        try:
            info = child.lstat()
            if stat.S_ISREG(info.st_mode) and info.st_uid == os.getuid():
                child.unlink()
                removed = True
        except FileNotFoundError:
            pass
    if removed:
        fsync_directory(directory)


def clean_signer_trust_temporary_files(directory):
    """Remove orphaned signer-trust temp files while locked."""
    prefix = '.sentinel-managed-signer-trust.'
    removed = False
    for child in directory.iterdir():
        if not child.name.startswith(prefix):
            continue
        try:
            info = child.lstat()
            if stat.S_ISREG(info.st_mode) and info.st_uid == os.getuid():
                child.unlink()
                removed = True
        except FileNotFoundError:
            pass
    if removed:
        fsync_directory(directory)


def clean_renewal_temporary_files(directory):
    """Remove orphaned renewal temp files while the directory lock is held."""
    prefix = '.device-ed25519.renewal.'
    removed = False
    for child in directory.iterdir():
        if not child.name.startswith(prefix):
            continue
        info = child.lstat()
        if not (stat.S_ISREG(info.st_mode) or stat.S_ISLNK(info.st_mode)):
            raise RuntimeError('unexpected renewal temporary object')
        child.unlink()
        removed = True
    if removed:
        fsync_directory(directory)


def clean_receipt_temporary_files(directory):
    """Remove orphaned receipt temp files while the directory lock is held."""
    prefix = '.device-ed25519.receipt.'
    removed = False
    for child in directory.iterdir():
        if not child.name.startswith(prefix):
            continue
        info = child.lstat()
        if not (stat.S_ISREG(info.st_mode) or stat.S_ISLNK(info.st_mode)):
            raise RuntimeError('unexpected receipt temporary object')
        child.unlink()
        removed = True
    if removed:
        fsync_directory(directory)


def valid_timestamp_text(value):
    """Return True for one bounded ISO-8601 timestamp with an explicit zone."""
    if not isinstance(value, str) or len(value) > 64 or not TIMESTAMP_TZ.fullmatch(value):
        return False
    try:
        datetime.datetime.fromisoformat(
            value[:-1] + '+00:00' if value.endswith('Z') else value)
    except ValueError:
        return False
    return True


def timestamp_datetime(value):
    """Parse one timestamp only after `valid_timestamp_text` accepted it."""
    return datetime.datetime.fromisoformat(
        value[:-1] + '+00:00' if value.endswith('Z') else value)


def exact_hex(value, length):
    """Return True for one exact-length lowercase hexadecimal string."""
    return (isinstance(value, str) and len(value) == length
            and HEXEVEN.fullmatch(value) is not None)


def valid_legacy_signer_trust(state):
    """Return True for the pre-revocation V1 signer-pin shape."""
    if not isinstance(state, dict) or len(state) != 3:
        return False
    if state.get('version') != LEGACY_SIGNER_TRUST_VERSION:
        return False
    tenant = state.get('tenant_id')
    signers = state.get('signers')
    if (not isinstance(tenant, str) or not UUID.fullmatch(tenant)
            or not isinstance(signers, list) or not 1 <= len(signers) <= 16):
        return False
    key_ids = set()
    fingerprints = set()
    for signer in signers:
        if not isinstance(signer, dict) or len(signer) != 3:
            return False
        key_id = signer.get('key_id')
        public_key = signer.get('public_key_hex')
        fingerprint = signer.get('key_fingerprint')
        if (not isinstance(key_id, str) or not IDENT.fullmatch(key_id)
                or not isinstance(public_key, str) or not HYBRID_SIGNER_KEY_HEX.fullmatch(public_key)
                or not isinstance(fingerprint, str) or not HEX64.fullmatch(fingerprint)):
            return False
        if hashlib.sha256(bytes.fromhex(public_key)).hexdigest() != fingerprint:
            return False
        if key_id in key_ids or fingerprint in fingerprints:
            return False
        key_ids.add(key_id)
        fingerprints.add(fingerprint)
    return True


def upgrade_signer_trust(state):
    """Normalize a valid legacy signer-pin state to the revocation shape."""
    if valid_signer_trust(state):
        return state
    if not valid_legacy_signer_trust(state):
        return None
    return {
        'version': SIGNER_TRUST_VERSION,
        'tenant_id': state['tenant_id'],
        'signers': [dict(signer, revoked=False) for signer in state['signers']],
    }


def valid_signer_trust(state):
    """Return True only for exact local signer trust-anchor state."""
    if not isinstance(state, dict) or len(state) != 3:
        return False
    if state.get('version') != SIGNER_TRUST_VERSION:
        return False
    tenant = state.get('tenant_id')
    signers = state.get('signers')
    if (not isinstance(tenant, str) or not UUID.fullmatch(tenant)
            or not isinstance(signers, list) or not 1 <= len(signers) <= 16):
        return False
    key_ids = set()
    fingerprints = set()
    for signer in signers:
        if not isinstance(signer, dict) or len(signer) != 4:
            return False
        if not isinstance(signer.get('revoked'), bool):
            return False
        key_id = signer.get('key_id')
        public_key = signer.get('public_key_hex')
        fingerprint = signer.get('key_fingerprint')
        if (not isinstance(key_id, str) or not IDENT.fullmatch(key_id)
                or not isinstance(public_key, str) or not HYBRID_SIGNER_KEY_HEX.fullmatch(public_key)
                or not isinstance(fingerprint, str) or not HEX64.fullmatch(fingerprint)):
            return False
        if hashlib.sha256(bytes.fromhex(public_key)).hexdigest() != fingerprint:
            return False
        if key_id in key_ids or fingerprint in fingerprints:
            return False
        key_ids.add(key_id)
        fingerprints.add(fingerprint)
    return True


def valid_enrollment_schedule(state):
    """Return True only for one exact local renewal-schedule record."""
    if not isinstance(state, dict) or len(state) != 5:
        return False
    if state.get('version') != ENROLLMENT_SCHEDULE_VERSION:
        return False
    for field in ('tenant_id', 'asset_id', 'enrollment_id'):
        value = state.get(field)
        if not isinstance(value, str) or not UUID.fullmatch(value):
            return False
    return valid_timestamp_text(state.get('renewed_through'))


def rotation_canonical(envelope):
    """Return the canonical rotation signing bytes for an already valid envelope."""
    return (
        ROTATION_DOMAIN + '\n'
        + '\n'.join(envelope[field] for field in ROTATION_FIELDS) + '\n'
    ).encode('ascii')


def valid_rotation_proof(proof):
    """Return True only for one exact, cryptographically valid rotation object."""
    if (not isinstance(proof, dict) or len(proof) != 6
            or any(field not in proof for field in (
                'envelope', 'token', 'old_public_key_hex', 'old_signature_hex',
                'new_public_key_hex', 'new_signature_hex',
            ))):
        return False
    envelope = proof['envelope']
    if (not isinstance(envelope, dict) or len(envelope) != len(ROTATION_FIELDS)
            or any(field not in envelope for field in ROTATION_FIELDS)):
        return False
    for field in ROTATION_FIELDS:
        value = envelope[field]
        if not isinstance(value, str):
            return False
        if field in ('rotation_id', 'tenant_id', 'asset_id', 'enrollment_id', 'invitation_id'):
            valid = UUID.fullmatch(value) is not None
        elif field in ('old_key_fingerprint', 'new_key_fingerprint', 'token_digest'):
            valid = HEX64.fullmatch(value) is not None
        else:
            valid = INTEGER.fullmatch(value) is not None
        if not valid:
            return False
    if envelope['old_key_fingerprint'] == envelope['new_key_fingerprint']:
        return False
    lifetime = int(envelope['expires_at']) - int(envelope['issued_at'])
    if lifetime <= 0 or lifetime > 300:
        return False
    token = proof['token']
    if (not isinstance(token, str) or not HEX64.fullmatch(token)
            or hashlib.sha256(token.encode('ascii')).hexdigest() != envelope['token_digest']):
        return False
    for key_field, fingerprint_field, signature_field in (
        ('old_public_key_hex', 'old_key_fingerprint', 'old_signature_hex'),
        ('new_public_key_hex', 'new_key_fingerprint', 'new_signature_hex'),
    ):
        public_key_hex = proof[key_field]
        signature_hex = proof[signature_field]
        if (not isinstance(public_key_hex, str) or len(public_key_hex) != 3968
                or not HEXEVEN.fullmatch(public_key_hex)
                or not isinstance(signature_hex, str) or len(signature_hex) != 6746
                or not HEXEVEN.fullmatch(signature_hex)
                or hashlib.sha256(bytes.fromhex(public_key_hex)).hexdigest()
                != envelope[fingerprint_field]):
            return False
        if not hybrid_signature_valid(
                signature_hex, public_key_hex, rotation_canonical(envelope)):
            return False
    return True


def renewal_canonical(envelope):
    """Return the canonical renewal signing bytes for an already valid envelope."""
    return (
        RENEWAL_DOMAIN + '\n'
        + '\n'.join(envelope[field] for field in RENEWAL_FIELDS) + '\n'
    ).encode('ascii')


def valid_renewal_proof(proof):
    """Return True only for one exact, cryptographically valid renewal object."""
    if (not isinstance(proof, dict) or len(proof) != 3
            or any(field not in proof for field in ('envelope', 'public_key_hex', 'signature_hex'))):
        return False
    envelope = proof['envelope']
    if (not isinstance(envelope, dict) or len(envelope) != len(RENEWAL_FIELDS)
            or any(field not in envelope for field in RENEWAL_FIELDS)):
        return False
    for field in RENEWAL_FIELDS:
        value = envelope[field]
        if not isinstance(value, str):
            return False
        if field in ('renewal_id', 'tenant_id', 'asset_id', 'enrollment_id'):
            valid = UUID.fullmatch(value) is not None
        elif field == 'key_fingerprint':
            valid = HEX64.fullmatch(value) is not None
        else:
            valid = INTEGER.fullmatch(value) is not None
        if not valid:
            return False
    lifetime = int(envelope['expires_at']) - int(envelope['issued_at'])
    if lifetime <= 0 or lifetime > 300:
        return False
    public_key_hex = proof['public_key_hex']
    signature_hex = proof['signature_hex']
    if (not isinstance(public_key_hex, str) or len(public_key_hex) != 3968
            or not HEXEVEN.fullmatch(public_key_hex)
            or not isinstance(signature_hex, str) or len(signature_hex) != 6746
            or not HEXEVEN.fullmatch(signature_hex)
            or hashlib.sha256(bytes.fromhex(public_key_hex)).hexdigest()
            != envelope['key_fingerprint']):
        return False
    if not hybrid_signature_valid(
            signature_hex, public_key_hex, renewal_canonical(envelope)):
        return False
    return True


def status_canonical(envelope):
    """Return the canonical enrollment-status signing bytes for a valid envelope."""
    return (
        STATUS_DOMAIN + '\n'
        + '\n'.join(envelope[field] for field in STATUS_FIELDS) + '\n'
    ).encode('ascii')


def valid_status_proof(proof):
    """Return True only for one exact, cryptographically valid status object."""
    if (not isinstance(proof, dict) or len(proof) != 3
            or any(field not in proof for field in ('envelope', 'public_key_hex', 'signature_hex'))):
        return False
    envelope = proof['envelope']
    if (not isinstance(envelope, dict) or len(envelope) != len(STATUS_FIELDS)
            or any(field not in envelope for field in STATUS_FIELDS)):
        return False
    for field in STATUS_FIELDS:
        value = envelope[field]
        if not isinstance(value, str):
            return False
        if field in ('status_id', 'tenant_id', 'asset_id', 'enrollment_id'):
            valid = UUID.fullmatch(value) is not None
        elif field == 'key_fingerprint':
            valid = HEX64.fullmatch(value) is not None
        else:
            valid = INTEGER.fullmatch(value) is not None
        if not valid:
            return False
    lifetime = int(envelope['expires_at']) - int(envelope['issued_at'])
    if lifetime <= 0 or lifetime > 300:
        return False
    public_key_hex = proof['public_key_hex']
    signature_hex = proof['signature_hex']
    if (not isinstance(public_key_hex, str) or len(public_key_hex) != 3968
            or not HEXEVEN.fullmatch(public_key_hex)
            or not isinstance(signature_hex, str) or len(signature_hex) != 6746
            or not HEXEVEN.fullmatch(signature_hex)
            or hashlib.sha256(bytes.fromhex(public_key_hex)).hexdigest()
            != envelope['key_fingerprint']):
        return False
    if not hybrid_signature_valid(
            signature_hex, public_key_hex, status_canonical(envelope)):
        return False
    return True


def receipt_canonical(envelope):
    """Return the canonical receipt signing bytes for a valid envelope."""
    return (
        RECEIPT_DOMAIN + '\n'
        + '\n'.join(envelope[field] for field in RECEIPT_FIELDS) + '\n'
    ).encode('ascii')


def valid_receipt_proof(proof, public_key_hex):
    """Return True only for an exact cryptographically valid receipt object."""
    if (not isinstance(proof, dict) or len(proof) != 2
            or any(field not in proof for field in ('envelope', 'signature_hex'))):
        return False
    envelope = proof['envelope']
    if (not isinstance(envelope, dict) or len(envelope) != len(RECEIPT_FIELDS)
            or any(field not in envelope for field in RECEIPT_FIELDS)):
        return False
    for field in RECEIPT_FIELDS:
        value = envelope[field]
        if not isinstance(value, str):
            return False
        if field in ('receipt_id', 'tenant_id', 'command_id', 'asset_id', 'enrollment_id'):
            valid = UUID.fullmatch(value) is not None
        elif field == 'nonce':
            valid = HEX64.fullmatch(value) is not None
        elif field == 'outcome':
            valid = value in RECEIPT_OUTCOMES
        else:
            valid = INTEGER.fullmatch(value) is not None
        if not valid:
            return False
    signature_hex = proof['signature_hex']
    if (not isinstance(public_key_hex, str) or len(public_key_hex) != 3968
            or not HEXEVEN.fullmatch(public_key_hex)
            or not isinstance(signature_hex, str) or len(signature_hex) != 6746
            or not HEXEVEN.fullmatch(signature_hex)):
        return False
    if not hybrid_signature_valid(
            signature_hex, public_key_hex, receipt_canonical(envelope)):
        return False
    return True


class DeviceKey:
    """One POSIX-lab Ed25519 device identity behind an owner-only file.

    This is a disposable-agent custody primitive, not production keychain,
    hardware-backed key storage, service installation or execution authority.
    The private seed is used only by the local cryptographic signer and the
    laboratory's strict owner-only atomic custody files; the public key,
    fingerprint and proof contain no private bytes.
    """

    def __init__(self, ed_private, ml_private):
        self._ed_private = ed_private
        self._ml_private = ml_private
        ed_public = ed_private.public_key().public_bytes(Encoding.Raw, PublicFormat.Raw)
        ml_public = ml_private.public_key().public_bytes_raw()
        self.public_key_hex = (ed_public + ml_public).hex()
        self.key_fingerprint = hashlib.sha256(
            bytes.fromhex(self.public_key_hex)).hexdigest()

    def _sign(self, message):
        """Return the exact hybrid composite signature hex for canonical bytes."""
        return (self._ed_private.sign(message) + self._ml_private.sign(message)).hex()

    @staticmethod
    def _text(public_key_hex, ed_seed_hex, ml_seed_hex):
        return (KEY_DOMAIN + public_key_hex.encode('ascii') + b'\n'
                + ed_seed_hex.encode('ascii') + b'\n'
                + ml_seed_hex.encode('ascii') + b'\n')

    @classmethod
    def _read(cls, path):
        fd = private_file(path, os.O_RDONLY)
        try:
            with os.fdopen(fd, 'rb', closefd=True) as file:
                raw = file.read(len(KEY_DOMAIN) + 3968 + 2 * 64 + 3)
                if file.read(1):
                    raise ValueError('device key file has trailing bytes')
        except PermissionError:
            raise
        except OSError:
            raise
        except Exception:
            raise ValueError('device key file is malformed') from None
        lines = raw.split(b'\n')
        try:
            public_key_hex = lines[1].decode('ascii') if len(lines) == 5 else ''
            ed_seed_hex = lines[2].decode('ascii') if len(lines) == 5 else ''
            ml_seed_hex = lines[3].decode('ascii') if len(lines) == 5 else ''
        except UnicodeDecodeError:
            raise ValueError('device key file is malformed') from None
        if (len(lines) != 5 or lines[0] + b'\n' != KEY_DOMAIN or lines[4] != b''
                or not HYBRID_KEY_HEX.fullmatch(public_key_hex)
                or not HEX64.fullmatch(ed_seed_hex) or not HEX64.fullmatch(ml_seed_hex)):
            raise ValueError('device key file is malformed')
        ed_private = Ed25519PrivateKey.from_private_bytes(bytes.fromhex(ed_seed_hex))
        ml_private = MLDSA65PrivateKey.from_seed_bytes(bytes.fromhex(ml_seed_hex))
        ed_derived = ed_private.public_key().public_bytes(Encoding.Raw, PublicFormat.Raw)
        ml_derived = ml_private.public_key().public_bytes_raw()
        if (ed_derived + ml_derived).hex() != public_key_hex:
            raise ValueError('device key file is inconsistent')
        return cls(ed_private, ml_private)

    @classmethod
    def load_or_create(cls, directory):
        """Load the exact device key, or atomically create it once for the lab."""
        directory = require_private_directory(directory)
        path = directory / 'device-ed25519.key'
        with private_lock(directory):
            try:
                return cls._read(path)
            except FileNotFoundError:
                pass
            ed_private = Ed25519PrivateKey.generate()
            ml_private = MLDSA65PrivateKey.generate()
            ed_seed = ed_private.private_bytes(Encoding.Raw, PrivateFormat.Raw, NoEncryption())
            ml_seed = ml_private.private_bytes_raw()
            ed_public = ed_private.public_key().public_bytes(Encoding.Raw, PublicFormat.Raw)
            ml_public = ml_private.public_key().public_bytes_raw()
            temporary = directory / ('.device-ed25519.key.' + os.urandom(12).hex())
            fd = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
            try:
                with os.fdopen(fd, 'wb', closefd=True) as file:
                    file.write(cls._text((ed_public + ml_public).hex(), ed_seed.hex(), ml_seed.hex()))
                    file.flush()
                    os.fsync(file.fileno())
                os.rename(temporary, path)
                directory_fd = os.open(directory, os.O_RDONLY)
                try:
                    os.fsync(directory_fd)
                finally:
                    os.close(directory_fd)
            except Exception:
                temporary.unlink(missing_ok=True)
                raise
            return cls(ed_private, ml_private)

    def enrollment_proof(self, organization, asset, invitation, token):
        """Return the exact V2 enrollment transport object for this device key.

        The invitation token remains the enrollment authority. The signature
        proves control of this device key only; it is not command, execution or
        device-change authority.
        """
        values = {'organization': organization, 'asset': asset, 'invitation': invitation}
        if (not all(isinstance(value, str) and UUID.fullmatch(value) for value in values.values())
                or not isinstance(token, str) or not HEX64.fullmatch(token)):
            raise ValueError('invalid enrollment proof fact')
        token_digest = hashlib.sha256(token.encode('ascii')).hexdigest()
        message = (
            ENROLLMENT_DOMAIN + '\n' + organization + '\n' + asset + '\n'
            + invitation + '\n'
            + self.key_fingerprint + '\n' + token_digest + '\n'
        ).encode('ascii')
        signature = self._sign(message)
        return {
            'organization': organization,
            'asset': asset,
            'invitation': invitation,
            'token': token,
            'publicKeyHex': self.public_key_hex,
            'signatureHex': signature,
        }

    def enrollment_renewal_proof(
        self, renewal, organization, asset, enrollment, issued_at, expires_at,
    ):
        """Return the exact transport object for one renewal proof.

        Renewal is identity maintenance for this already enrolled key only. It
        is not dispatch, execution, current authority or proof that the device
        remains healthy. The caller supplies the fresh renewal identity and
        whole-second freshness window; this method only validates and signs the
        exact canonical facts.
        """
        uuids = {
            'renewal_id': renewal,
            'tenant_id': organization,
            'asset_id': asset,
            'enrollment_id': enrollment,
        }
        if (not all(isinstance(value, str) and UUID.fullmatch(value) for value in uuids.values())
                or not isinstance(issued_at, str) or not INTEGER.fullmatch(issued_at)
                or not isinstance(expires_at, str) or not INTEGER.fullmatch(expires_at)):
            raise ValueError('invalid enrollment renewal fact')
        lifetime = int(expires_at) - int(issued_at)
        if lifetime <= 0 or lifetime > 300:
            raise ValueError('invalid enrollment renewal freshness window')
        envelope = {
            'renewal_id': renewal,
            'tenant_id': organization,
            'asset_id': asset,
            'enrollment_id': enrollment,
            'key_fingerprint': self.key_fingerprint,
            'issued_at': issued_at,
            'expires_at': expires_at,
        }
        message = renewal_canonical(envelope)
        return {
            'envelope': envelope,
            'public_key_hex': self.public_key_hex,
            'signature_hex': self._sign(message),
        }

    def enrollment_status_proof(
        self, status, organization, asset, enrollment, issued_at, expires_at,
    ):
        """Return one fresh exact proof for reading this enrollment's status.

        Status polling is read-only device-control reconciliation. The proof
        is not dispatch, execution, renewal, current authority or device-health
        evidence. A lost response may be retried with a newly signed status
        identity; because the read has no mutation to reconcile, replayed
        identities are refused rather than replaying stale snapshots.
        """
        uuids = {
            'status_id': status,
            'tenant_id': organization,
            'asset_id': asset,
            'enrollment_id': enrollment,
        }
        if (not all(isinstance(value, str) and UUID.fullmatch(value) for value in uuids.values())
                or not isinstance(issued_at, str) or not INTEGER.fullmatch(issued_at)
                or not isinstance(expires_at, str) or not INTEGER.fullmatch(expires_at)):
            raise ValueError('invalid enrollment status fact')
        lifetime = int(expires_at) - int(issued_at)
        if lifetime <= 0 or lifetime > 300:
            raise ValueError('invalid enrollment status freshness window')
        envelope = {
            'status_id': status,
            'tenant_id': organization,
            'asset_id': asset,
            'enrollment_id': enrollment,
            'key_fingerprint': self.key_fingerprint,
            'issued_at': issued_at,
            'expires_at': expires_at,
        }
        message = status_canonical(envelope)
        return {
            'envelope': envelope,
            'public_key_hex': self.public_key_hex,
            'signature_hex': self._sign(message),
        }

    def enrollment_rotation_proof(
        self, replacement, rotation, organization, asset, enrollment, invitation,
        token, issued_at, expires_at,
    ):
        """Return the exact transport object for one enrollment-key rotation.

        Both keys sign the same canonical facts: the current key authorizes
        replacement and the replacement proves possession. Rotation is identity
        maintenance only; it is not compromise recovery by itself, dispatch,
        execution or proof of device health. The caller supplies the fresh
        rotation identity, administrator rotation token and freshness window;
        safe local custody replacement is a separate decision after server
        acceptance.
        """
        uuids = {
            'rotation_id': rotation,
            'tenant_id': organization,
            'asset_id': asset,
            'enrollment_id': enrollment,
            'invitation_id': invitation,
        }
        if (not isinstance(replacement, DeviceKey)
                or not all(isinstance(value, str) and UUID.fullmatch(value) for value in uuids.values())
                or not isinstance(token, str) or not HEX64.fullmatch(token)
                or not isinstance(issued_at, str) or not INTEGER.fullmatch(issued_at)
                or not isinstance(expires_at, str) or not INTEGER.fullmatch(expires_at)):
            raise ValueError('invalid enrollment rotation fact')
        if self.key_fingerprint == replacement.key_fingerprint:
            raise ValueError('rotation replacement key must be distinct')
        lifetime = int(expires_at) - int(issued_at)
        if lifetime <= 0 or lifetime > 300:
            raise ValueError('invalid enrollment rotation freshness window')
        envelope = {
            'rotation_id': rotation,
            'tenant_id': organization,
            'asset_id': asset,
            'enrollment_id': enrollment,
            'invitation_id': invitation,
            'old_key_fingerprint': self.key_fingerprint,
            'new_key_fingerprint': replacement.key_fingerprint,
            'token_digest': hashlib.sha256(token.encode('ascii')).hexdigest(),
            'issued_at': issued_at,
            'expires_at': expires_at,
        }
        message = rotation_canonical(envelope)
        return {
            'envelope': envelope,
            'token': token,
            'old_public_key_hex': self.public_key_hex,
            'old_signature_hex': self._sign(message),
            'new_public_key_hex': replacement.public_key_hex,
            'new_signature_hex': replacement._sign(message),
        }

    @staticmethod
    def _validate_rotation_acceptance(outcome, proof):
        """Require the exact endpoint acceptance facts for one pending rotation."""
        envelope = proof['envelope']
        if (not isinstance(outcome, dict) or len(outcome) != 4
                or outcome.get('status') != 'rotated'
                or outcome.get('rotation_id') != envelope['rotation_id']
                or outcome.get('new_key_fingerprint') != envelope['new_key_fingerprint']
                or not valid_timestamp_text(outcome.get('rotated_at'))):
            raise ValueError('invalid rotation acceptance')

    @classmethod
    def _read_rotation_state(cls, path):
        """Read and independently verify one pending replacement state file."""
        fd = private_file(path, os.O_RDONLY)
        try:
            with os.fdopen(fd, 'rb', closefd=True) as file:
                raw = file.read(MAX_ROTATION_STATE_BYTES + 1)
                if len(raw) > MAX_ROTATION_STATE_BYTES:
                    raise ValueError('rotation state is too large')
        except PermissionError:
            raise
        except OSError:
            raise
        except Exception:
            raise ValueError('rotation state is malformed') from None
        try:
            state = json.loads(raw.decode('utf-8'))
        except (UnicodeDecodeError, json.JSONDecodeError):
            raise ValueError('rotation state is malformed') from None
        if (not isinstance(state, dict) or len(state) != 4
                or state.get('version') != ROTATION_STATE_VERSION
                or not isinstance(state.get('replacement_ed_seed_hex'), str)
                or not HEX64.fullmatch(state['replacement_ed_seed_hex'])
                or not isinstance(state.get('replacement_ml_seed_hex'), str)
                or not HEX64.fullmatch(state['replacement_ml_seed_hex'])
                or 'proof' not in state):
            raise ValueError('rotation state is malformed')
        replacement = cls(
            Ed25519PrivateKey.from_private_bytes(bytes.fromhex(state['replacement_ed_seed_hex'])),
            MLDSA65PrivateKey.from_seed_bytes(bytes.fromhex(state['replacement_ml_seed_hex'])))
        proof = state['proof']
        if (not valid_rotation_proof(proof)
                or replacement.key_fingerprint != proof['envelope']['new_key_fingerprint']):
            raise ValueError('rotation state is inconsistent')
        return proof, replacement

    @classmethod
    def _rotation_state_or_none(cls, path):
        try:
            return cls._read_rotation_state(path)
        except FileNotFoundError:
            return None
        except (OSError, ValueError):
            raise RuntimeError('pending rotation state is inconsistent') from None

    @classmethod
    def prepare_rotation(
        cls, directory, rotation, organization, asset, enrollment, invitation,
        token, issued_at, expires_at,
    ):
        """Prepare or exactly reconcile one pending rotation replacement.

        The replacement seed and exact proof stay together in one strict
        owner-only state file before any network submission. An identical call
        after interruption returns the identical proof and replacement;
        conflicting input or inconsistent state fails closed. This method does
        not submit the proof or replace the active key.
        """
        directory = require_private_directory(directory)
        key_path = directory / 'device-ed25519.key'
        state_path = directory / 'device-ed25519.rotation'
        facts = (
            rotation, organization, asset, enrollment, invitation, token,
            issued_at, expires_at,
        )
        with private_lock(directory):
            clean_rotation_temporary_files(directory)
            current = cls._read(key_path)
            existing = cls._rotation_state_or_none(state_path)
            if existing is not None:
                proof, replacement = existing
                envelope = proof['envelope']
                if current.key_fingerprint == envelope['new_key_fingerprint']:
                    raise RuntimeError('rotation already committed; run recovery')
                if current.key_fingerprint != envelope['old_key_fingerprint']:
                    raise RuntimeError('pending rotation does not match the active key')
                retry = current.enrollment_rotation_proof(replacement, *facts)
                # ML-DSA signing is hedged, so exact retry compares the
                # deterministic proof content; the stored hybrid signatures
                # are cryptographically re-verified when the state is read.
                deterministic = lambda value: {
                    field: fact for field, fact in value.items()
                    if not field.endswith('_signature_hex')
                }
                if deterministic(retry) != deterministic(proof):
                    raise RuntimeError('conflicting pending rotation')
                return proof
            replacement = cls(Ed25519PrivateKey.generate(), MLDSA65PrivateKey.generate())
            proof = current.enrollment_rotation_proof(replacement, *facts)
            state = {
                'version': ROTATION_STATE_VERSION,
                'replacement_ed_seed_hex': replacement._ed_private.private_bytes(
                    Encoding.Raw, PrivateFormat.Raw, NoEncryption()).hex(),
                'replacement_ml_seed_hex': replacement._ml_private.private_bytes_raw().hex(),
                'proof': proof,
            }
            raw = json.dumps(state, sort_keys=True, separators=(',', ':')).encode('ascii') + b'\n'
            write_private_atomic(state_path, raw)
            return proof

    @classmethod
    def pending_rotation_proof(cls, directory):
        """Return the verified pending rotation proof, or None when none exists."""
        directory = require_private_directory(directory)
        key_path = directory / 'device-ed25519.key'
        state_path = directory / 'device-ed25519.rotation'
        with private_lock(directory):
            clean_rotation_temporary_files(directory)
            existing = cls._rotation_state_or_none(state_path)
            if existing is None:
                return None
            proof, _replacement = existing
            current = cls._read(key_path)
            envelope = proof['envelope']
            if current.key_fingerprint == envelope['new_key_fingerprint']:
                raise RuntimeError('rotation already committed; run recovery')
            if current.key_fingerprint != envelope['old_key_fingerprint']:
                raise RuntimeError('pending rotation does not match the active key')
            return proof

    @classmethod
    def commit_rotation(cls, directory, outcome):
        """Replace custody only after exact server acceptance evidence.

        Custody replacement is ordered: validate the exact acceptance, atomically
        replace the active key with the verified replacement, then remove the
        pending state. Repeating the same acceptance while interrupted state
        remains reconciles instead of rotating again. After cleanup, only a
        well-formed acceptance for the already active replacement fingerprint
        reconciles; it causes no further mutation. Any mismatched acceptance,
        active key or state fails closed before mutation.
        """
        directory = require_private_directory(directory)
        key_path = directory / 'device-ed25519.key'
        state_path = directory / 'device-ed25519.rotation'
        with private_lock(directory):
            clean_rotation_temporary_files(directory)
            current = cls._read(key_path)
            existing = cls._rotation_state_or_none(state_path)
            if existing is None:
                if (isinstance(outcome, dict) and len(outcome) == 4
                        and outcome.get('status') == 'rotated'
                        and isinstance(outcome.get('rotation_id'), str)
                        and UUID.fullmatch(outcome['rotation_id'])
                        and outcome.get('new_key_fingerprint') == current.key_fingerprint
                        and valid_timestamp_text(outcome.get('rotated_at'))):
                    return current
                if isinstance(outcome, dict):
                    raise ValueError('invalid rotation acceptance')
                raise RuntimeError('no pending rotation')
            proof, replacement = existing
            cls._validate_rotation_acceptance(outcome, proof)
            envelope = proof['envelope']
            if current.key_fingerprint == envelope['new_key_fingerprint']:
                state_path.unlink()
                fsync_directory(directory)
                return current
            if current.key_fingerprint != envelope['old_key_fingerprint']:
                raise RuntimeError('pending rotation does not match the active key')
            write_private_atomic(
                key_path,
                cls._text(
                    replacement.public_key_hex,
                    replacement._ed_private.private_bytes(
                        Encoding.Raw, PrivateFormat.Raw, NoEncryption()).hex(),
                    replacement._ml_private.private_bytes_raw().hex()))
            state_path.unlink()
            fsync_directory(directory)
            return cls._read(key_path)

    @classmethod
    def abort_rotation(cls, directory, rotation):
        """Discard only the matching uncommitted pending replacement state."""
        directory = require_private_directory(directory)
        key_path = directory / 'device-ed25519.key'
        state_path = directory / 'device-ed25519.rotation'
        with private_lock(directory):
            clean_rotation_temporary_files(directory)
            existing = cls._rotation_state_or_none(state_path)
            if existing is None:
                return False
            proof, _replacement = existing
            envelope = proof['envelope']
            if rotation != envelope['rotation_id']:
                raise ValueError('rotation abort identity mismatch')
            current = cls._read(key_path)
            if current.key_fingerprint == envelope['new_key_fingerprint']:
                raise RuntimeError('rotation already committed; cannot abort')
            if current.key_fingerprint != envelope['old_key_fingerprint']:
                raise RuntimeError('pending rotation does not match the active key')
            state_path.unlink()
            fsync_directory(directory)
            return True

    @classmethod
    def recover_rotation(cls, directory):
        """Classify interrupted rotation custody without inventing authority.

        Returns `none`, `pending`, `committed` or `inconsistent`. A committed
        state left behind by a crash after key replacement is removed because no
        further decision is needed. Malformed or contradictory state is retained
        for operator disposal and never silently overwritten.
        """
        directory = require_private_directory(directory)
        key_path = directory / 'device-ed25519.key'
        state_path = directory / 'device-ed25519.rotation'
        with private_lock(directory):
            clean_rotation_temporary_files(directory)
            try:
                proof, _replacement = cls._read_rotation_state(state_path)
            except FileNotFoundError:
                return 'none'
            except (OSError, ValueError):
                return 'inconsistent'
            try:
                current = cls._read(key_path)
            except (OSError, ValueError):
                return 'inconsistent'
            envelope = proof['envelope']
            if current.key_fingerprint == envelope['new_key_fingerprint']:
                try:
                    state_path.unlink()
                    fsync_directory(directory)
                except OSError:
                    return 'inconsistent'
                return 'committed'
            if current.key_fingerprint == envelope['old_key_fingerprint']:
                return 'pending'
            return 'inconsistent'

    @staticmethod
    def _validate_renewal_acceptance(outcome, proof):
        """Require the exact endpoint acceptance facts for one pending renewal."""
        if (not isinstance(outcome, dict) or len(outcome) != 3
                or outcome.get('status') != 'renewed'
                or outcome.get('renewal_id') != proof['envelope']['renewal_id']
                or not valid_timestamp_text(outcome.get('renewed_through'))):
            raise ValueError('invalid renewal acceptance')

    @classmethod
    def _read_renewal_state(cls, path):
        """Read and independently verify one pending renewal state file."""
        fd = private_file(path, os.O_RDONLY)
        try:
            with os.fdopen(fd, 'rb', closefd=True) as file:
                raw = file.read(MAX_ROTATION_STATE_BYTES + 1)
                if len(raw) > MAX_ROTATION_STATE_BYTES:
                    raise ValueError('renewal state is too large')
        except PermissionError:
            raise
        except OSError:
            raise
        except Exception:
            raise ValueError('renewal state is malformed') from None
        try:
            state = json.loads(raw.decode('utf-8'))
        except (UnicodeDecodeError, json.JSONDecodeError):
            raise ValueError('renewal state is malformed') from None
        if (not isinstance(state, dict) or len(state) != 2
                or state.get('version') != RENEWAL_STATE_VERSION
                or 'proof' not in state
                or not valid_renewal_proof(state['proof'])):
            raise ValueError('renewal state is malformed')
        return state['proof']

    @classmethod
    def _renewal_state_or_none(cls, path):
        try:
            return cls._read_renewal_state(path)
        except FileNotFoundError:
            return None
        except (OSError, ValueError):
            raise RuntimeError('pending renewal state is inconsistent') from None

    @classmethod
    def prepare_renewal(
        cls, directory, renewal, organization, asset, enrollment, issued_at, expires_at,
    ):
        """Prepare or exactly reconcile one pending renewal proof.

        The exact proof is stored before any network submission so a lost
        response retries the same renewal instead of inventing another identity.
        Conflicting input or inconsistent state fails closed. Once prepared,
        the proof is self-contained so exact retry can survive a concurrent key
        rotation. This method does not submit the proof or schedule a service
        loop.
        """
        directory = require_private_directory(directory)
        key_path = directory / 'device-ed25519.key'
        state_path = directory / 'device-ed25519.renewal'
        facts = (renewal, organization, asset, enrollment, issued_at, expires_at)
        with private_lock(directory):
            clean_renewal_temporary_files(directory)
            current = cls._read(key_path)
            existing = cls._renewal_state_or_none(state_path)
            if existing is not None:
                envelope = existing['envelope']
                if (renewal != envelope['renewal_id']
                        or organization != envelope['tenant_id']
                        or asset != envelope['asset_id']
                        or enrollment != envelope['enrollment_id']
                        or issued_at != envelope['issued_at']
                        or expires_at != envelope['expires_at']):
                    raise RuntimeError('conflicting pending renewal')
                return existing
            proof = current.enrollment_renewal_proof(*facts)
            state = {'version': RENEWAL_STATE_VERSION, 'proof': proof}
            raw = json.dumps(state, sort_keys=True, separators=(',', ':')).encode('ascii') + b'\n'
            write_private_atomic(state_path, raw)
            return proof

    @classmethod
    def prepare_scheduled_renewal(
        cls, directory, renewal, organization, asset, enrollment, issued_at, expires_at,
        expected_schedule=None,
    ):
        """Prepare one scheduled renewal, with existing exact retry taking precedence.

        One enrolled scope can have only one pending scheduled renewal in this
        laboratory. If a same-scope proof is already durable, it is returned
        unchanged even though the caller supplied fresh replacement facts: that
        pending proof is the only exact reconciliation evidence for a possibly
        lost response. Conflicting scope or malformed new facts fail closed. When
        the caller supplies the schedule used for its due decision, that exact
        schedule is rechecked under the lifecycle lock before a new proof is
        created. This detects a concurrent acceptance that advanced the schedule;
        the scheduler's separate whole-step lock covers acceptances that leave a
        long-lived expiry unchanged. This method still creates no timer, service
        loop or network submission.
        """
        directory = require_private_directory(directory)
        uuids = {
            'renewal_id': renewal,
            'tenant_id': organization,
            'asset_id': asset,
            'enrollment_id': enrollment,
        }
        if (not all(isinstance(value, str) and UUID.fullmatch(value) for value in uuids.values())
                or not isinstance(issued_at, str) or not INTEGER.fullmatch(issued_at)
                or not isinstance(expires_at, str) or not INTEGER.fullmatch(expires_at)):
            raise ValueError('invalid enrollment renewal fact')
        lifetime = int(expires_at) - int(issued_at)
        if lifetime <= 0 or lifetime > 300:
            raise ValueError('invalid enrollment renewal freshness window')
        key_path = directory / 'device-ed25519.key'
        state_path = directory / 'device-ed25519.renewal'
        with private_lock(directory):
            clean_renewal_temporary_files(directory)
            existing = cls._renewal_state_or_none(state_path)
            if existing is not None:
                envelope = existing['envelope']
                if (organization != envelope['tenant_id']
                        or asset != envelope['asset_id']
                        or enrollment != envelope['enrollment_id']):
                    raise RuntimeError('conflicting pending renewal')
                return existing
            if expected_schedule is not None:
                clean_enrollment_temporary_files(directory)
                current_schedule = cls._enrollment_schedule_or_none(
                    directory / 'device-ed25519.enrollment')
                if current_schedule != expected_schedule:
                    raise RuntimeError('stale enrollment schedule')
            current = cls._read(key_path)
            proof = current.enrollment_renewal_proof(
                renewal, organization, asset, enrollment, issued_at, expires_at)
            state = {'version': RENEWAL_STATE_VERSION, 'proof': proof}
            raw = json.dumps(state, sort_keys=True, separators=(',', ':')).encode('ascii') + b'\n'
            write_private_atomic(state_path, raw)
            return proof

    @classmethod
    def pending_renewal_proof(cls, directory):
        """Return the verified pending renewal proof, or None when none exists."""
        directory = require_private_directory(directory)
        state_path = directory / 'device-ed25519.renewal'
        with private_lock(directory):
            clean_renewal_temporary_files(directory)
            existing = cls._renewal_state_or_none(state_path)
            if existing is None:
                return None
            return existing

    @staticmethod
    def _validate_enrollment_outcome(outcome):
        """Require the exact enrollment response carrying server expiry."""
        if (not isinstance(outcome, dict) or len(outcome) != 3
                or outcome.get('status') != 'enrolled'
                or not isinstance(outcome.get('enrollment_id'), str)
                or not UUID.fullmatch(outcome['enrollment_id'])
                or not valid_timestamp_text(outcome.get('enrolled_through'))):
            raise ValueError('invalid enrollment acceptance')

    @classmethod
    def _read_enrollment_schedule(cls, path):
        """Read and validate one owner-only local enrollment schedule."""
        fd = private_file(path, os.O_RDONLY)
        try:
            with os.fdopen(fd, 'rb', closefd=True) as file:
                raw = file.read(MAX_ENROLLMENT_SCHEDULE_BYTES + 1)
                if len(raw) > MAX_ENROLLMENT_SCHEDULE_BYTES:
                    raise ValueError('enrollment schedule is too large')
        except PermissionError:
            raise
        except OSError:
            raise
        except Exception:
            raise ValueError('enrollment schedule is malformed') from None
        try:
            state = json.loads(raw.decode('utf-8'))
        except (UnicodeDecodeError, json.JSONDecodeError):
            raise ValueError('enrollment schedule is malformed') from None
        if not valid_enrollment_schedule(state):
            raise ValueError('enrollment schedule is malformed')
        return state

    @classmethod
    def _enrollment_schedule_or_none(cls, path):
        try:
            return cls._read_enrollment_schedule(path)
        except FileNotFoundError:
            return None
        except (OSError, ValueError):
            raise RuntimeError('enrollment schedule is inconsistent') from None

    @staticmethod
    def _write_enrollment_schedule(path, organization, asset, enrollment, renewed_through):
        """Atomically replace the exact local renewal schedule input."""
        state = {
            'version': ENROLLMENT_SCHEDULE_VERSION,
            'tenant_id': organization,
            'asset_id': asset,
            'enrollment_id': enrollment,
            'renewed_through': renewed_through,
        }
        raw = json.dumps(state, sort_keys=True, separators=(',', ':')).encode('ascii') + b'\n'
        write_private_atomic(path, raw)
        return state

    @classmethod
    def enrollment_schedule(cls, directory):
        """Return the validated local enrollment schedule input, or None."""
        directory = require_private_directory(directory)
        path = directory / 'device-ed25519.enrollment'
        with private_lock(directory):
            clean_enrollment_temporary_files(directory)
            return cls._enrollment_schedule_or_none(path)

    @classmethod
    def record_enrollment_schedule(cls, directory, organization, asset, outcome):
        """Record server enrollment expiry as monotonic scheduling input.

        An exact retry reconciles, a newer timestamp advances the same enrolled
        scope, and an older duplicate cannot move the schedule backwards.
        Conflicting enrolled scope or malformed endpoint evidence fails closed.
        The caller or laboratory scheduler chooses when renewal is due; no
        production timer or service loop exists here.
        """
        directory = require_private_directory(directory)
        if (not isinstance(organization, str) or not UUID.fullmatch(organization)
                or not isinstance(asset, str) or not UUID.fullmatch(asset)):
            raise ValueError('invalid enrollment schedule scope')
        cls._validate_enrollment_outcome(outcome)
        enrollment = outcome['enrollment_id']
        renewed_through = outcome['enrolled_through']
        path = directory / 'device-ed25519.enrollment'
        with private_lock(directory):
            clean_enrollment_temporary_files(directory)
            existing = cls._enrollment_schedule_or_none(path)
            if existing is not None:
                if (existing['tenant_id'] != organization
                        or existing['asset_id'] != asset
                        or existing['enrollment_id'] != enrollment):
                    raise RuntimeError('conflicting enrollment schedule')
                existing_time = timestamp_datetime(existing['renewed_through'])
                outcome_time = timestamp_datetime(renewed_through)
                if outcome_time <= existing_time:
                    return existing
            return cls._write_enrollment_schedule(
                path, organization, asset, enrollment, renewed_through)

    @classmethod
    def _read_signer_trust(cls, path):
        """Read and validate owner-only local signer trust-anchor state."""
        fd = private_file(path, os.O_RDONLY)
        try:
            with os.fdopen(fd, 'rb', closefd=True) as file:
                raw = file.read(MAX_SIGNER_TRUST_BYTES + 1)
                if len(raw) > MAX_SIGNER_TRUST_BYTES:
                    raise ValueError('signer trust state is too large')
        except PermissionError:
            raise
        except OSError:
            raise
        except Exception:
            raise ValueError('signer trust state is malformed') from None
        try:
            state = json.loads(raw.decode('utf-8'))
        except (UnicodeDecodeError, json.JSONDecodeError):
            raise ValueError('signer trust state is malformed') from None
        upgraded = upgrade_signer_trust(state)
        if upgraded is None:
            raise ValueError('signer trust state is malformed')
        return upgraded

    @classmethod
    def _signer_trust_or_none(cls, path):
        try:
            return cls._read_signer_trust(path)
        except FileNotFoundError:
            return None
        except (OSError, ValueError):
            raise RuntimeError('signer trust state is inconsistent') from None

    @classmethod
    def signer_trust(cls, directory):
        """Return validated local signer trust-anchor state, or None.

        This is a local pinning primitive only. The provisioning authority that
        chooses the first pin and the compromise-recovery authorization path
        remain separate unresolved operational decisions.
        """
        directory = require_private_directory(directory)
        path = directory / 'sentinel-managed-signer-trust'
        with private_lock(directory):
            clean_signer_trust_temporary_files(directory)
            return cls._signer_trust_or_none(path)

    @classmethod
    def record_signer_trust(
        cls, directory, organization, key_id, public_key_hex, key_fingerprint,
    ):
        """Add one exact tenant-scoped signer pin or reconcile its exact retry.

        A repeated exact fact converges. The same key identity can never be
        overwritten with different key material, and one fingerprint cannot be
        rebound to another key identity. This method records a local trust pin;
        it does not decide who may provision that pin, rotate it or recover
        from compromise.
        """
        directory = require_private_directory(directory)
        if (not isinstance(organization, str) or not UUID.fullmatch(organization)
                or not isinstance(key_id, str) or not IDENT.fullmatch(key_id)
                or not isinstance(public_key_hex, str) or not HYBRID_SIGNER_KEY_HEX.fullmatch(public_key_hex)
                or not isinstance(key_fingerprint, str) or not HEX64.fullmatch(key_fingerprint)
                or hashlib.sha256(bytes.fromhex(public_key_hex)).hexdigest() != key_fingerprint):
            raise ValueError('invalid signer trust anchor')
        path = directory / 'sentinel-managed-signer-trust'
        addition = {
            'key_id': key_id,
            'public_key_hex': public_key_hex,
            'key_fingerprint': key_fingerprint,
            'revoked': False,
        }
        with private_lock(directory):
            clean_signer_trust_temporary_files(directory)
            existing = cls._signer_trust_or_none(path)
            if existing is None:
                signers = [addition]
            else:
                if existing['tenant_id'] != organization:
                    raise RuntimeError('conflicting signer trust scope')
                signers = list(existing['signers'])
                for signer in signers:
                    if signer['key_id'] == key_id:
                        if signer == addition or (
                                signer['revoked']
                                and signer['key_id'] == addition['key_id']
                                and signer['public_key_hex'] == addition['public_key_hex']
                                and signer['key_fingerprint'] == addition['key_fingerprint']):
                            return existing
                        raise RuntimeError('conflicting signer trust anchor')
                    if signer['key_fingerprint'] == key_fingerprint:
                        raise RuntimeError('conflicting signer trust fingerprint')
                if len(signers) >= 16:
                    raise RuntimeError('signer trust anchor limit reached')
                signers.append(addition)
            signers.sort(key=lambda signer: signer['key_id'])
            state = {
                'version': SIGNER_TRUST_VERSION,
                'tenant_id': organization,
                'signers': signers,
            }
            raw = json.dumps(state, sort_keys=True, separators=(',', ':')).encode('ascii') + b'\n'
            write_private_atomic(path, raw)
            return state

    @classmethod
    def record_signer_revocation(
        cls, directory, organization, key_id, public_key_hex, key_fingerprint,
    ):
        """Monotonically revoke one exact pinned signer or reconcile exact retry.

        The revocation marker is durable inside this laboratory trust store and
        cannot be cleared by re-recording the same pin. It is only the local
        state primitive: the authorization evidence, distribution channel and
        production recovery procedure that should trigger it remain unresolved.
        Unknown pins return None rather than creating trust or authority.
        """
        directory = require_private_directory(directory)
        if (not isinstance(organization, str) or not UUID.fullmatch(organization)
                or not isinstance(key_id, str) or not IDENT.fullmatch(key_id)
                or not isinstance(public_key_hex, str) or not HYBRID_SIGNER_KEY_HEX.fullmatch(public_key_hex)
                or not isinstance(key_fingerprint, str) or not HEX64.fullmatch(key_fingerprint)
                or hashlib.sha256(bytes.fromhex(public_key_hex)).hexdigest() != key_fingerprint):
            raise ValueError('invalid signer revocation')
        path = directory / 'sentinel-managed-signer-trust'
        with private_lock(directory):
            clean_signer_trust_temporary_files(directory)
            existing = cls._signer_trust_or_none(path)
            if existing is None or existing['tenant_id'] != organization:
                return None
            signers = []
            matched = False
            conflict = False
            for signer in existing['signers']:
                updated = dict(signer)
                if signer['key_id'] == key_id:
                    if (signer['public_key_hex'] != public_key_hex
                            or signer['key_fingerprint'] != key_fingerprint):
                        conflict = True
                    else:
                        matched = True
                        updated['revoked'] = True
                signers.append(updated)
            if conflict:
                raise RuntimeError('conflicting signer revocation')
            if not matched:
                return None
            prior = next(signer for signer in existing['signers'] if signer['key_id'] == key_id)
            if prior['revoked']:
                return existing
            state = {
                'version': SIGNER_TRUST_VERSION,
                'tenant_id': organization,
                'signers': signers,
            }
            raw = json.dumps(state, sort_keys=True, separators=(',', ':')).encode('ascii') + b'\n'
            write_private_atomic(path, raw)
            return state

    @classmethod
    def accept_command_work(cls, directory, work, now):
        """Bind one exact dispatcher work package to durable replay intent.

        The untrusted work object must have the exact dispatcher shape, matching
        signer/device public-key fingerprints, this active device key, the
        tenant-scoped local signer trust pin and the tenant/asset/enrollment
        scope already recorded from server enrollment evidence. Only then is
        the canonical signed command verified and passed
        to the durable replay journal. This binds transport evidence to local
        intent; it is not network dispatch, server revalidation at execution
        time, command execution or independent host verification. Refused input
        returns None; inconsistent local custody/schedule state fails closed.
        """
        directory = require_private_directory(directory)
        if (not isinstance(work, dict) or len(work) != len(COMMAND_WORK_FIELDS)
                or any(field not in work for field in COMMAND_WORK_FIELDS)):
            return None
        envelope = work['envelope']
        if not isinstance(envelope, dict):
            return None
        if (not exact_hex(work['signature_hex'], 6746)
                or not exact_hex(work['device_public_key_hex'], 3968)
                or not exact_hex(work['device_key_fingerprint'], 64)
                or not exact_hex(work['signer_public_key_hex'], 3968)
                or not exact_hex(work['signer_key_fingerprint'], 64)):
            return None
        if (hashlib.sha256(bytes.fromhex(work['device_public_key_hex'])).hexdigest()
                != work['device_key_fingerprint']):
            return None
        if (hashlib.sha256(bytes.fromhex(work['signer_public_key_hex'])).hexdigest()
                != work['signer_key_fingerprint']):
            return None
        key_path = directory / 'device-ed25519.key'
        schedule_path = directory / 'device-ed25519.enrollment'
        trust_path = directory / 'sentinel-managed-signer-trust'
        with private_lock(directory):
            clean_enrollment_temporary_files(directory)
            clean_signer_trust_temporary_files(directory)
            current = cls._read(key_path)
            schedule = cls._enrollment_schedule_or_none(schedule_path)
            trust = cls._signer_trust_or_none(trust_path)
            if schedule is None or trust is None or trust['tenant_id'] != schedule['tenant_id']:
                return None
            if (work['device_public_key_hex'] != current.public_key_hex
                    or work['device_key_fingerprint'] != current.key_fingerprint):
                return None
            if (envelope.get('tenant_id') != schedule['tenant_id']
                    or envelope.get('asset_id') != schedule['asset_id']
                    or envelope.get('enrollment_id') != schedule['enrollment_id']):
                return None
            signer = next(
                (item for item in trust['signers'] if item['key_id'] == envelope.get('key_id')),
                None)
            if (signer is None
                    or signer['public_key_hex'] != work['signer_public_key_hex']
                    or signer['key_fingerprint'] != work['signer_key_fingerprint']):
                return None
            return Journal(directory).begin_verified_command(
                envelope, work['parameters_hex'], work['signature_hex'],
                work['signer_public_key_hex'], now, allow_new=not signer['revoked'])

    @classmethod
    def commit_renewal(cls, directory, outcome):
        """Remove pending state only after exact renewal acceptance evidence.

        Renewal commit has no key mutation: the server acceptance is evidence
        that the exact proof was recorded, after which local retry state can be
        cleared. Repeating a well-formed acceptance after cleanup reconciles
        without changing anything. Before retry state is removed, the exact scope
        and accepted `renewed_through` are atomically advanced in the local
        enrollment schedule. No production timer, service loop or automatic
        service submission is created here.
        """
        directory = require_private_directory(directory)
        state_path = directory / 'device-ed25519.renewal'
        with private_lock(directory):
            clean_renewal_temporary_files(directory)
            existing = cls._renewal_state_or_none(state_path)
            if existing is None:
                if (isinstance(outcome, dict) and len(outcome) == 3
                        and outcome.get('status') == 'renewed'
                        and isinstance(outcome.get('renewal_id'), str)
                        and UUID.fullmatch(outcome['renewal_id'])
                        and valid_timestamp_text(outcome.get('renewed_through'))):
                    return outcome['renewed_through']
                if isinstance(outcome, dict):
                    raise ValueError('invalid renewal acceptance')
                raise RuntimeError('no pending renewal')
            cls._validate_renewal_acceptance(outcome, existing)
            envelope = existing['envelope']
            schedule_path = directory / 'device-ed25519.enrollment'
            clean_enrollment_temporary_files(directory)
            schedule = cls._enrollment_schedule_or_none(schedule_path)
            if schedule is not None:
                if (schedule['tenant_id'] != envelope['tenant_id']
                        or schedule['asset_id'] != envelope['asset_id']
                        or schedule['enrollment_id'] != envelope['enrollment_id']):
                    raise RuntimeError('conflicting enrollment schedule')
                if timestamp_datetime(schedule['renewed_through']) > timestamp_datetime(
                        outcome['renewed_through']):
                    raise RuntimeError('enrollment schedule is newer than renewal acceptance')
            cls._write_enrollment_schedule(
                schedule_path, envelope['tenant_id'], envelope['asset_id'],
                envelope['enrollment_id'], outcome['renewed_through'])
            state_path.unlink()
            fsync_directory(directory)
            return outcome['renewed_through']

    @classmethod
    def abort_renewal(cls, directory, renewal):
        """Discard only the matching pending renewal proof state."""
        directory = require_private_directory(directory)
        state_path = directory / 'device-ed25519.renewal'
        with private_lock(directory):
            clean_renewal_temporary_files(directory)
            existing = cls._renewal_state_or_none(state_path)
            if existing is None:
                return False
            if renewal != existing['envelope']['renewal_id']:
                raise ValueError('renewal abort identity mismatch')
            state_path.unlink()
            fsync_directory(directory)
            return True

    @classmethod
    def recover_renewal(cls, directory):
        """Report `none`, `pending` or `inconsistent` renewal retry state."""
        directory = require_private_directory(directory)
        state_path = directory / 'device-ed25519.renewal'
        with private_lock(directory):
            clean_renewal_temporary_files(directory)
            try:
                proof = cls._read_renewal_state(state_path)
            except FileNotFoundError:
                return 'none'
            except (OSError, ValueError):
                return 'inconsistent'
            return 'pending'

    @classmethod
    def _read_receipt_state(cls, path):
        """Read and independently verify one pending receipt state file."""
        fd = private_file(path, os.O_RDONLY)
        try:
            with os.fdopen(fd, 'rb', closefd=True) as file:
                raw = file.read(MAX_ROTATION_STATE_BYTES + 1)
                if len(raw) > MAX_ROTATION_STATE_BYTES:
                    raise ValueError('receipt state is too large')
        except PermissionError:
            raise
        except OSError:
            raise
        except Exception:
            raise ValueError('receipt state is malformed') from None
        try:
            state = json.loads(raw.decode('utf-8'))
        except (UnicodeDecodeError, json.JSONDecodeError):
            raise ValueError('receipt state is malformed') from None
        if (not isinstance(state, dict) or len(state) != 3
                or state.get('version') != RECEIPT_STATE_VERSION
                or not isinstance(state.get('public_key_hex'), str)
                or not valid_receipt_proof(state.get('proof'), state['public_key_hex'])):
            raise ValueError('receipt state is malformed')
        return state['proof'], state['public_key_hex']

    @classmethod
    def _receipt_state_or_none(cls, path):
        try:
            return cls._read_receipt_state(path)
        except FileNotFoundError:
            return None
        except (OSError, ValueError):
            raise RuntimeError('pending receipt state is inconsistent') from None

    @staticmethod
    def _write_receipt_state(path, proof, public_key_hex):
        state = {
            'version': RECEIPT_STATE_VERSION,
            'proof': proof,
            'public_key_hex': public_key_hex,
        }
        raw = json.dumps(state, sort_keys=True, separators=(',', ':')).encode('ascii') + b'\n'
        write_private_atomic(path, raw)

    @classmethod
    def prepare_receipt(
        cls, directory, receipt, organization, command, asset, enrollment,
        receipted_at,
    ):
        """Prepare or exactly reconcile one evidence-bound receipt proof.

        The outcome is derived from the exact durable journal state rather than
        caller-controlled copy: `observed` maps to `succeeded`, while recorded
        executor `refused`, `failed`, `partial` and restart `unknown` states map
        to the same server outcomes. A fresh random one-use nonce is generated
        for a new receipt identity; it is deliberately not the command digest,
        so nonterminal evidence does not consume the command's only chance to
        report a later truthful terminal outcome. The exact proof is stored
        before network submission so a lost response retries the same receipt
        identity and nonce. This method neither submits the proof nor treats
        device-attributed evidence as independent host verification.
        """
        directory = require_private_directory(directory)
        key_path = directory / 'device-ed25519.key'
        state_path = directory / 'device-ed25519.receipt'
        schedule_path = directory / 'device-ed25519.enrollment'
        facts = (receipt, organization, command, asset, enrollment)
        with private_lock(directory):
            clean_receipt_temporary_files(directory)
            current = cls._read(key_path)
            existing = cls._receipt_state_or_none(state_path)
            if existing is not None:
                proof, _public_key_hex = existing
                envelope = proof['envelope']
                if (receipt != envelope['receipt_id']
                        or organization != envelope['tenant_id']
                        or command != envelope['command_id']
                        or asset != envelope['asset_id']
                        or enrollment != envelope['enrollment_id']
                        or receipted_at != envelope['receipted_at']):
                    raise RuntimeError('conflicting pending receipt')
                return proof
            schedule = cls._enrollment_schedule_or_none(schedule_path)
            if schedule is None:
                return None
            if (organization != schedule['tenant_id']
                    or asset != schedule['asset_id']
                    or enrollment != schedule['enrollment_id']):
                return None
            record = Journal(directory).run_record(command)
            if record is None:
                return None
            outcome = {
                'observed': 'succeeded',
                'refused': 'refused',
                'failed': 'failed',
                'partial': 'partial',
                'unknown': 'unknown',
            }.get(record['state'])
            if outcome is None:
                return None
            proof = current.receipt_proof(
                *facts, os.urandom(32).hex(), outcome, receipted_at)
            cls._write_receipt_state(state_path, proof, current.public_key_hex)
            return proof

    @classmethod
    def pending_receipt_proof(cls, directory):
        """Return the verified pending receipt proof, or None when none exists."""
        directory = require_private_directory(directory)
        state_path = directory / 'device-ed25519.receipt'
        with private_lock(directory):
            clean_receipt_temporary_files(directory)
            existing = cls._receipt_state_or_none(state_path)
            if existing is None:
                return None
            proof, _public_key_hex = existing
            return proof

    @staticmethod
    def _validate_receipt_acceptance(outcome, receipt=None):
        """Require exact receipt-endpoint acceptance evidence."""
        if (not isinstance(outcome, dict) or len(outcome) != 2
                or outcome.get('status') != 'recorded'
                or not isinstance(outcome.get('receipt_id'), str)
                or not UUID.fullmatch(outcome['receipt_id'])
                or (receipt is not None and outcome['receipt_id'] != receipt)):
            raise ValueError('invalid receipt acceptance')

    @classmethod
    def commit_receipt(cls, directory, outcome):
        """Clear pending state only after exact receipt acceptance evidence.

        Repeating a well-formed acceptance after cleanup reconciles without
        changing anything. The method performs no execution, host verification
        or server revalidation; it only completes the local exact-retry
        transport lifecycle.
        """
        directory = require_private_directory(directory)
        state_path = directory / 'device-ed25519.receipt'
        with private_lock(directory):
            clean_receipt_temporary_files(directory)
            existing = cls._receipt_state_or_none(state_path)
            if existing is None:
                cls._validate_receipt_acceptance(outcome)
                return outcome['receipt_id']
            proof, _public_key_hex = existing
            receipt = proof['envelope']['receipt_id']
            cls._validate_receipt_acceptance(outcome, receipt)
            state_path.unlink()
            fsync_directory(directory)
            return receipt

    @classmethod
    def abort_receipt(cls, directory, receipt):
        """Discard only the matching pending receipt proof state."""
        directory = require_private_directory(directory)
        state_path = directory / 'device-ed25519.receipt'
        with private_lock(directory):
            clean_receipt_temporary_files(directory)
            existing = cls._receipt_state_or_none(state_path)
            if existing is None:
                return False
            proof, _public_key_hex = existing
            if receipt != proof['envelope']['receipt_id']:
                raise ValueError('receipt abort identity mismatch')
            state_path.unlink()
            fsync_directory(directory)
            return True

    @classmethod
    def recover_receipt(cls, directory):
        """Report `none`, `pending` or `inconsistent` receipt retry state."""
        directory = require_private_directory(directory)
        state_path = directory / 'device-ed25519.receipt'
        with private_lock(directory):
            clean_receipt_temporary_files(directory)
            try:
                cls._read_receipt_state(state_path)
            except FileNotFoundError:
                return 'none'
            except (OSError, ValueError):
                return 'inconsistent'
            return 'pending'

    def receipt_proof(
        self, receipt, organization, command, asset, enrollment, nonce, outcome,
        receipted_at,
    ):
        """Return the exact transport object for one device-attributed receipt.

        The caller supplies the server-issued command identity, nonce and honest
        terminal outcome. This method only validates and signs the canonical
        facts. It does not execute the command, verify the host independently,
        prove current enrollment authority or consume the nonce; SQL remains
        responsible for those stateful decisions.
        """
        uuids = {
            'receipt_id': receipt,
            'tenant_id': organization,
            'command_id': command,
            'asset_id': asset,
            'enrollment_id': enrollment,
        }
        if (not all(isinstance(value, str) and UUID.fullmatch(value) for value in uuids.values())
                or not isinstance(nonce, str) or not HEX64.fullmatch(nonce)
                or not isinstance(outcome, str) or outcome not in RECEIPT_OUTCOMES
                or not isinstance(receipted_at, str)
                or not INTEGER.fullmatch(receipted_at)):
            raise ValueError('invalid receipt fact')
        envelope = {
            'receipt_id': receipt,
            'tenant_id': organization,
            'command_id': command,
            'asset_id': asset,
            'enrollment_id': enrollment,
            'nonce': nonce,
            'outcome': outcome,
            'receipted_at': receipted_at,
        }
        message = (
            RECEIPT_DOMAIN + '\n'
            + '\n'.join(envelope[field] for field in RECEIPT_FIELDS) + '\n'
        ).encode('ascii')
        return {
            'envelope': envelope,
            'signature_hex': self._sign(message),
        }


def parse_loopback_firewall_parameters(capability, policy_version, parameters_hex):
    """Parse the exact registered loopback firewall policy or return None.

    The shape intentionally mirrors the server-side policy definitions: four
    UTF-8 lines plus a terminal empty line, fixed field order, canonical decimal
    ports and distinct service/management ports. Policy version 1 is the
    forward loopback service drop; version 2 is its exact rollback. This parser
    is input validation only; it is not approval, dispatch or execution
    authority.
    """
    operations = {
        '1': 'loopback_service_drop',
        '2': 'loopback_service_drop_rollback',
    }
    operation = operations.get(policy_version)
    if capability != 'host_firewall' or operation is None:
        return None
    if (not isinstance(parameters_hex, str) or len(parameters_hex) % 2
            or len(parameters_hex) > MAX_PARAMETERS_BYTES * 2
            or not HEXEVEN.fullmatch(parameters_hex)):
        return None
    try:
        text = bytes.fromhex(parameters_hex).decode('utf-8')
    except (UnicodeDecodeError, ValueError):
        return None
    lines = text.split('\n')
    if (len(lines) != 5
            or lines[0] != 'DUTIVA-SENTINEL-HOST-FIREWALL-V1'
            or lines[1] != operation
            or not lines[2].startswith('service_port=')
            or not lines[3].startswith('management_port=')
            or lines[4] != ''):
        return None
    service_text = lines[2][len('service_port='):]
    management_text = lines[3][len('management_port='):]
    decimal = re.compile(r'(?:0|[1-9][0-9]{0,4})\Z')
    if not decimal.fullmatch(service_text) or not decimal.fullmatch(management_text):
        return None
    service = int(service_text)
    management = int(management_text)
    if (not 1 <= service <= 65535 or not 1 <= management <= 65535
            or service == management):
        return None
    return {
        'operation': operation,
        'service_port': service,
        'management_port': management,
    }


def hybrid_signature_valid(signature_hex, public_key_hex, canonical):
    """Verify both halves of the ADR-0039 hybrid Ed25519 + ML-DSA-65 composite.

    The composite layout matches the edge verifier exactly: the first 32 key
    bytes are Ed25519, the remaining 1952 are ML-DSA-65; the first 64
    signature bytes are Ed25519, the remaining 3309 are ML-DSA-65. Either half
    failing — or malformed composite material — fails closed.
    """
    if len(signature_hex) != 6746 or len(public_key_hex) != 3968:
        return False
    try:
        key = bytes.fromhex(public_key_hex)
        signature = bytes.fromhex(signature_hex)
        Ed25519PublicKey.from_public_bytes(key[:32]).verify(signature[:64], canonical)
        MLDSA65PublicKey.from_public_bytes(key[32:]).verify(signature[64:], canonical)
    except (InvalidSignature, ValueError):
        return False
    return True


def verified_command_digest(
    envelope, parameters_hex, signature_hex, public_key_hex, now, require_freshness=True,
):
    """Return the canonical command digest only when every exact fact verifies.

    This is cryptographic transport verification for one signed command. It is
    not signer-registry lookup, tenant authority, replay consumption, dispatch
    authorization, execution or independent host verification. Invalid or
    refused input returns None rather than partial evidence.
    """
    if (not isinstance(envelope, dict) or len(envelope) != len(COMMAND_FIELDS)
            or any(field not in envelope for field in COMMAND_FIELDS)):
        return None
    values = {}
    for field in COMMAND_FIELDS:
        value = envelope[field]
        if not isinstance(value, str):
            return None
        if field in COMMAND_UUID_FIELDS:
            valid = UUID.fullmatch(value) is not None
        elif field == 'key_id':
            valid = IDENT.fullmatch(value) is not None
        elif field in COMMAND_INTEGER_FIELDS:
            valid = INTEGER.fullmatch(value) is not None
        elif field == 'parameters_sha256':
            valid = HEX64.fullmatch(value) is not None
        else:
            valid = True
        if not valid or '\r' in value or '\n' in value:
            return None
        values[field] = value
    if values['capability'] not in COMMAND_CAPABILITIES:
        return None
    lifetime = int(values['expires_at']) - int(values['issued_at'])
    if lifetime <= 0 or lifetime > 300:
        return None
    if (not isinstance(parameters_hex, str) or len(parameters_hex) % 2
            or len(parameters_hex) > MAX_PARAMETERS_BYTES * 2
            or not HEXEVEN.fullmatch(parameters_hex)):
        return None
    if (not isinstance(signature_hex, str) or len(signature_hex) != 6746
            or not HEXEVEN.fullmatch(signature_hex)
            or not isinstance(public_key_hex, str) or len(public_key_hex) != 3968
            or not HEXEVEN.fullmatch(public_key_hex)):
        return None
    if require_freshness and (
            not isinstance(now, int) or isinstance(now, bool)
            or abs(now) > MAX_SAFE_INTEGER
            or now < int(values['issued_at']) or now >= int(values['expires_at'])):
        return None
    parameters = bytes.fromhex(parameters_hex)
    if hashlib.sha256(parameters).hexdigest() != values['parameters_sha256']:
        return None
    canonical = (
        COMMAND_DOMAIN + '\n'
        + '\n'.join(values[field] for field in COMMAND_FIELDS) + '\n'
    ).encode('ascii')
    if not hybrid_signature_valid(signature_hex, public_key_hex, canonical):
        return None
    return hashlib.sha256(canonical).hexdigest()


class Journal:
    """Single-agent fixture. Parent directory must already be private and trusted."""
    def __init__(self, directory):
        if os.name != 'posix':
            raise RuntimeError('POSIX lab only')
        directory = require_private_directory(directory)
        self.path = directory / 'agent.sqlite'
        fd = private_file(self.path, os.O_CREAT | os.O_RDWR)
        os.close(fd)
        with closing(self.connect()) as db, db:
            db.executescript("""CREATE TABLE IF NOT EXISTS runs(
              command TEXT PRIMARY KEY, digest TEXT NOT NULL, state TEXT NOT NULL);
              CREATE UNIQUE INDEX IF NOT EXISTS one_unresolved ON runs((1))
                WHERE state IN ('applying','unknown');
              CREATE TABLE IF NOT EXISTS run_mutation(
                command TEXT PRIMARY KEY, digest TEXT NOT NULL);
              CREATE TABLE IF NOT EXISTS offboarding(
                id INTEGER PRIMARY KEY CHECK(id=1), digest TEXT NOT NULL,
                state TEXT NOT NULL CHECK(state IN ('offboarding','unknown','offboarded')));""")

    def connect(self):
        db = sqlite3.connect(self.path, timeout=5)
        db.execute('PRAGMA synchronous=FULL')
        return db

    def begin_verified_command(
        self, envelope, parameters_hex, signature_hex, public_key_hex, now,
        allow_new=True,
    ):
        """Persist durable intent for one verified command without reusing it.

        A `begun` result means the exact command digest was newly persisted as
        local intent; it is still not execution authorization. An `exact_retry`
        result only reports the already persisted state for the identical
        command and digest, so a caller can reconcile instead of executing a
        duplicate. `allow_new=False` permits only that exact reconciliation;
        it never converts expired, revoked or otherwise withdrawn authority
        into a new first begin. Altered reuse, unresolved concurrent work,
        lifecycle blocks and every verification failure return None.
        """
        digest = verified_command_digest(
            envelope, parameters_hex, signature_hex, public_key_hex, now,
            require_freshness=False)
        if digest is None:
            return None
        command = envelope['command_id']
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            if db.execute('SELECT 1 FROM offboarding WHERE id=1').fetchone():
                return None
            row = db.execute(
                'SELECT digest, state FROM runs WHERE command=?', (command,)).fetchone()
            if row:
                if row[0] != digest:
                    return None
                return {
                    'status': 'exact_retry',
                    'state': row[1],
                    'command_id': command,
                    'command_digest': digest,
                }
            if not allow_new:
                return None
            if (not isinstance(now, int) or isinstance(now, bool)
                    or abs(now) > MAX_SAFE_INTEGER
                    or now < int(envelope['issued_at']) or now >= int(envelope['expires_at'])):
                return None
            try:
                db.execute("INSERT INTO runs VALUES(?,?,'applying')", (command, digest))
            except sqlite3.IntegrityError:
                return None
            return {
                'status': 'begun',
                'state': 'applying',
                'command_id': command,
                'command_digest': digest,
            }

    def begin_fixture(self, command, digest):
        """Persist intent before a hypothetical apply; not authorization."""
        if not isinstance(command, str) or not IDENT.fullmatch(command):
            raise ValueError('invalid command identity')
        if not isinstance(digest, str) or not DIGEST.fullmatch(digest):
            raise ValueError('invalid payload digest')
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            if db.execute('SELECT 1 FROM offboarding WHERE id=1').fetchone():
                return False
            try:
                db.execute("INSERT INTO runs VALUES(?,?,'applying')", (command, digest))
            except sqlite3.IntegrityError:
                return False
            return True

    def begin_offboarding_fixture(self, digest):
        """Persist terminal local offboarding intent before removal work.

        The same digest is an exact idempotent retry, including after a restart
        left the outcome unknown. A different digest never reuses the terminal
        lifecycle operation. This fixture is not service uninstallation.
        """
        if not isinstance(digest, str) or not DIGEST.fullmatch(digest):
            raise ValueError('invalid offboarding digest')
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            row = db.execute('SELECT digest FROM offboarding WHERE id=1').fetchone()
            if row:
                return row[0] == digest
            unresolved = db.execute("""SELECT 1 FROM runs
                WHERE state IN ('applying','unknown') LIMIT 1""").fetchone()
            if unresolved:
                return False
            db.execute("INSERT INTO offboarding VALUES(1,?,'offboarding')", (digest,))
            return True

    def recover_after_restart(self):
        """Call only after exclusive ownership of the stopped agent is established."""
        with closing(self.connect()) as db, db:
            runs = db.execute("UPDATE runs SET state='unknown' WHERE state='applying'").rowcount
            offboarding = db.execute("""UPDATE offboarding SET state='unknown'
                WHERE state='offboarding'""").rowcount
            return runs + offboarding

    def mark_mutation_started(self, command, digest):
        """Durable record that mutation may begin for one exact operation."""
        if not isinstance(command, str) or not IDENT.fullmatch(command):
            raise ValueError('invalid command identity')
        if not isinstance(digest, str) or not DIGEST.fullmatch(digest):
            raise ValueError('invalid payload digest')
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            row = db.execute(
                'SELECT state FROM runs WHERE command=? AND digest=?', (command, digest)).fetchone()
            if not row or row[0] != 'applying':
                return False
            existing = db.execute(
                'SELECT digest FROM run_mutation WHERE command=?', (command,)).fetchone()
            if existing:
                return existing[0] == digest
            return db.execute(
                'INSERT INTO run_mutation VALUES(?,?)', (command, digest)).rowcount == 1

    def mutation_started(self, command, digest):
        """Return whether mutation was durably marked for one exact operation."""
        with closing(self.connect()) as db:
            row = db.execute(
                'SELECT 1 FROM run_mutation WHERE command=? AND digest=?',
                (command, digest)).fetchone()
            return row is not None

    def record_executor_outcome(self, command, digest, outcome):
        """Record one exact executor outcome without overwriting final evidence.

        `refused` and `failed` are terminal for this command identity. `partial`
        remains reconciliable: it can retry as the same partial outcome, later
        close as failed through executor evidence, or close as observed only
        through independent positive evidence. Repeating the same outcome is
        reconciliation, never a new execution.
        """
        if not isinstance(command, str) or not IDENT.fullmatch(command):
            raise ValueError('invalid command identity')
        if not isinstance(digest, str) or not DIGEST.fullmatch(digest):
            raise ValueError('invalid payload digest')
        if outcome not in ('refused', 'failed', 'partial'):
            return False
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            row = db.execute(
                'SELECT state FROM runs WHERE command=? AND digest=?', (command, digest)).fetchone()
            if not row:
                return False
            state = row[0]
            if state == outcome:
                return True
            if state in ('observed', 'refused', 'failed'):
                return False
            if outcome == 'refused' and state != 'applying':
                return False
            if outcome in ('failed', 'partial') and state not in ('applying', 'unknown', 'partial'):
                return False
            return db.execute("""UPDATE runs SET state=? WHERE command=? AND digest=?
                AND state IN ('applying','unknown','partial')""",
                              (outcome, command, digest)).rowcount == 1

    def record_independent_observation(self, command, digest, observed):
        """Close exact work only on positive independent observation evidence."""
        if observed is not True:
            return False
        with closing(self.connect()) as db, db:
            return db.execute("""UPDATE runs SET state='observed' WHERE command=?
                AND digest=? AND state IN ('applying','unknown','partial')""", (command, digest)).rowcount == 1

    def record_observation_fixture(self, command, digest, observed):
        """Fixture compatibility wrapper around independent observation recording."""
        return self.record_independent_observation(command, digest, observed)

    def record_offboarding_observation_fixture(self, digest, observed):
        """Close exact offboarding only on independent removal evidence."""
        if not isinstance(digest, str) or not DIGEST.fullmatch(digest):
            raise ValueError('invalid offboarding digest')
        if observed is not True:
            return False
        with closing(self.connect()) as db, db:
            row = db.execute('SELECT state FROM offboarding WHERE id=1 AND digest=?',
                             (digest,)).fetchone()
            if not row:
                return False
            if row[0] == 'offboarded':
                return True
            return db.execute("""UPDATE offboarding SET state='offboarded'
                WHERE id=1 AND digest=? AND state IN ('offboarding','unknown')""",
                              (digest,)).rowcount == 1

    def run_record(self, command):
        """Return the exact durable digest/state pair for one command, if any."""
        with closing(self.connect()) as db:
            row = db.execute(
                'SELECT digest, state FROM runs WHERE command=?', (command,)).fetchone()
            return {'digest': row[0], 'state': row[1]} if row else None

    def state(self, command):
        with closing(self.connect()) as db:
            row = db.execute('SELECT state FROM runs WHERE command=?', (command,)).fetchone()
            return row[0] if row else None

    def offboarding_state(self):
        with closing(self.connect()) as db:
            row = db.execute('SELECT state FROM offboarding WHERE id=1').fetchone()
            return row[0] if row else None
