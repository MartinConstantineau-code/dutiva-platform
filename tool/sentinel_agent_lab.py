"""ADR-0037 local agent laboratory: discovery, key custody and run journal.

No command execution, network transport or service installation. POSIX
private-directory journal and disposable device-key signing only; production
keychain custody and Windows storage are not implemented. A signed receipt is
a device-attributed report, never independent proof that a host state changed.
"""
import hashlib
import os
import platform
import re
import shutil
import sqlite3
import stat
from contextlib import closing, contextmanager
from pathlib import Path

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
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
KEY_DOMAIN = b'DUTIVA-SENTINEL-DEVICE-KEY-V1\n'
ENROLLMENT_DOMAIN = 'DUTIVA-SENTINEL-ENROLLMENT-V2'
RENEWAL_DOMAIN = 'DUTIVA-SENTINEL-ENROLLMENT-RENEWAL-V1'
RENEWAL_FIELDS = (
    'renewal_id', 'tenant_id', 'asset_id', 'enrollment_id', 'key_fingerprint',
    'issued_at', 'expires_at',
)
RECEIPT_DOMAIN = 'DUTIVA-SENTINEL-RECEIPT-V1'
RECEIPT_FIELDS = (
    'receipt_id', 'tenant_id', 'command_id', 'asset_id', 'enrollment_id',
    'nonce', 'outcome', 'receipted_at',
)
RECEIPT_OUTCOMES = frozenset(('refused', 'succeeded', 'failed', 'partial', 'unknown'))
INTEGER = re.compile(r'[1-9][0-9]{0,14}\Z')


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


class DeviceKey:
    """One POSIX-lab Ed25519 device identity behind an owner-only file.

    This is a disposable-agent custody primitive, not production keychain,
    hardware-backed key storage, service installation or execution authority.
    The private seed never leaves the object except to the local cryptographic
    signer; the public key, fingerprint and proof contain no private bytes.
    """

    def __init__(self, private):
        self._private = private
        self.public_key_hex = private.public_key().public_bytes(
            Encoding.Raw, PublicFormat.Raw).hex()
        self.key_fingerprint = hashlib.sha256(
            bytes.fromhex(self.public_key_hex)).hexdigest()

    @staticmethod
    def _text(public_key_hex, seed_hex):
        return (KEY_DOMAIN + public_key_hex.encode('ascii') + b'\n'
                + seed_hex.encode('ascii') + b'\n')

    @classmethod
    def _read(cls, path):
        fd = private_file(path, os.O_RDONLY)
        try:
            with os.fdopen(fd, 'rb', closefd=True) as file:
                raw = file.read(len(KEY_DOMAIN) + 130)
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
            public_key_hex = lines[1].decode('ascii') if len(lines) == 4 else ''
            seed_hex = lines[2].decode('ascii') if len(lines) == 4 else ''
        except UnicodeDecodeError:
            raise ValueError('device key file is malformed') from None
        if (len(lines) != 4 or lines[0] + b'\n' != KEY_DOMAIN or lines[3] != b''
                or not HEX64.fullmatch(public_key_hex) or not HEX64.fullmatch(seed_hex)):
            raise ValueError('device key file is malformed')
        private = Ed25519PrivateKey.from_private_bytes(bytes.fromhex(seed_hex))
        derived = private.public_key().public_bytes(Encoding.Raw, PublicFormat.Raw).hex()
        if derived != public_key_hex:
            raise ValueError('device key file is inconsistent')
        return cls(private)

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
            private = Ed25519PrivateKey.generate()
            seed = private.private_bytes(Encoding.Raw, PrivateFormat.Raw, NoEncryption())
            public = private.public_key().public_bytes(Encoding.Raw, PublicFormat.Raw)
            temporary = directory / ('.device-ed25519.key.' + os.urandom(12).hex())
            fd = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
            try:
                with os.fdopen(fd, 'wb', closefd=True) as file:
                    file.write(cls._text(public.hex(), seed.hex()))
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
            return cls(private)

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
        signature = self._private.sign(message).hex()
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
        message = (
            RENEWAL_DOMAIN + '\n'
            + '\n'.join(envelope[field] for field in RENEWAL_FIELDS) + '\n'
        ).encode('ascii')
        return {
            'envelope': envelope,
            'public_key_hex': self.public_key_hex,
            'signature_hex': self._private.sign(message).hex(),
        }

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
            'signature_hex': self._private.sign(message).hex(),
        }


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
              CREATE TABLE IF NOT EXISTS offboarding(
                id INTEGER PRIMARY KEY CHECK(id=1), digest TEXT NOT NULL,
                state TEXT NOT NULL CHECK(state IN ('offboarding','unknown','offboarded')));""")

    def connect(self):
        db = sqlite3.connect(self.path, timeout=5)
        db.execute('PRAGMA synchronous=FULL')
        return db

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

    def record_observation_fixture(self, command, digest, observed):
        """Synthetic independent observation; false or missing stays unresolved."""
        if observed is not True:
            return False
        with closing(self.connect()) as db, db:
            return db.execute("""UPDATE runs SET state='observed' WHERE command=?
                AND digest=? AND state IN ('applying','unknown')""", (command, digest)).rowcount == 1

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

    def state(self, command):
        with closing(self.connect()) as db:
            row = db.execute('SELECT state FROM runs WHERE command=?', (command,)).fetchone()
            return row[0] if row else None

    def offboarding_state(self):
        with closing(self.connect()) as db:
            row = db.execute('SELECT state FROM offboarding WHERE id=1').fetchone()
            return row[0] if row else None
