#!/usr/bin/env python3
"""Static checks only; does not replace Android or Firestore emulator tests."""
from pathlib import Path
from xml.etree import ElementTree as ET
import re

root = Path(__file__).resolve().parents[1]
res = root / "app/src/main/res"
java = root / "app/src/main/java/com/example"
def strings(folder):
    result = {}
    for xml in (res / folder).glob("*.xml"):
        if xml.name not in {"reliability.xml", "finance_backup.xml", "strings.xml"}:
            continue
        for item in ET.parse(xml).getroot():
            if item.tag not in {"string", "plurals"}:
                continue
            name = item.attrib["name"]
            assert name not in result, name
            result[name] = "".join(item.itertext())
    return result

en, fr = strings("values"), strings("values-fr-rCA")
keys = {key for key in en if key.startswith(("reliability_", "backup_"))}
assert keys == {key for key in fr if key.startswith(("reliability_", "backup_"))}
for key in keys:
    assert sorted(set(re.findall(r"%\d+\$[sd]", en[key]))) == sorted(set(re.findall(r"%\d+\$[sd]", fr[key])))
refs = set()
for path in java.rglob("*.kt"):
    refs.update(re.findall(r"R\.(?:string|plurals)\.((?:reliability|backup)_\w+)", path.read_text()))
assert refs == keys, (refs - keys, keys - refs)

repo = (java / "data/KindBudgetRepository.kt").read_text()
streams = repo.split("fun observeUserProfile", 1)[1].split("fun observeCoachMessages", 1)[0]
assert streams.count("snapshots(MetadataChanges.INCLUDE)") == 7
assert streams.count("snapshot.metadata.hasPendingWrites()") == 7
for func in ["transferBudgetBetweenBuckets", "contributeToSavingsGoal", "revertSavingsContribution", "logDebtPayment", "revertDebtPayment"]:
    part = repo.split("suspend fun " + func, 1)[1].split("suspend fun ", 1)[0]
    assert "db.runTransaction" in part and "tx.get(" in part and "tx.update(" in part
backup = (java / "data/FinanceBackupRepository.kt").read_text()
assert "Source.SERVER" in backup and "result.metadata.hasPendingWrites()" in backup
assert "require(backup.owner == uid)" in backup
assert "BackupRestorePlanner.components" in backup and "BackupRestorePlanner.missingComponents" in backup
assert "requireMatchingExisting" in backup and "BackupRecordMismatchException" in backup
assert "actual.toDate().time == value.toDate().time" in backup
assert "val missing = chunk.filter { !snapshots.getValue(it).exists() }" in backup
assert 'tx.delete(room)' in backup and '"room" -> continue' in backup
codec = (java / "data/FinanceBackupCodec.kt").read_text()
crypto = (java / "data/PassphraseBackupCrypto.kt").read_text()
assert '"AES/GCM/NoPadding"' in crypto and "600_000" in crypto and 'cipher.updateAAD' in crypto
assert 'FORECAST_EVENTS("plannedEvents"' in codec and '"reviewed", "revision", "editToken"' in codec
assert '"revision" to 1L' in backup
local_store = (java / "data/local/LocalFinanceStore.kt").read_text()
local_backup_codec = (java / "data/local/LocalFinanceBackupCodec.kt").read_text()
local_backup_repo = (java / "data/local/LocalFinanceBackupRepository.kt").read_text()
assert 'KINDBUDGET-LOCAL-BACKUP-1' in local_backup_codec and '16 * 1024 * 1024' in local_backup_codec
assert 'local_documents' in local_backup_codec and 'local_mutations' in local_backup_codec
assert 'LocalBackupPayloadValidator.validate' in local_backup_codec
assert 'decodeRegisteredRoom' in local_backup_codec and 'decodePaydayPlan' in local_backup_codec
assert 'store.transact(ownerId)' in local_backup_repo and 'tx.restoreDocument' in local_backup_repo
assert 'will not overwrite it' in local_backup_repo and 'LocalBackupJson.canonical' in local_backup_repo
main_activity = (java / "MainActivity.kt").read_text()
assert 'financeBackupAvailable = !isLocalAccount' not in main_activity
assert 'showFinanceBackup && !isLocalAccount' not in main_activity
local_encryption = (java / "data/local/LocalDatabaseEncryption.kt").read_text()
gradle = (root / "app/build.gradle.kts").read_text()
assert "implementation(libs.sqlcipher.android)" in gradle
assert "openHelperFactory(LocalDatabaseEncryption.prepareAndCreateFactory" in local_store
assert "exportSchema = true" in local_store
assert "payloadJson = if (deleted) null else document.payloadJson" in local_store
assert "sqlcipher_export" in local_encryption and "PRAGMA encrypted.user_version" in local_encryption
assert "AndroidKeyStore" in local_encryption and "randomHex(32)" in local_encryption
assert "android:allowBackup=\"false\"" in (root / "app/src/main/AndroidManifest.xml").read_text()
for path in ["backup_rules.xml", "data_extraction_rules.xml"]:
    ET.parse(res / "xml" / path)
print(f"PASS: {len(keys)} bilingual reliability/backup resources, placeholders and reference parity")
print("PASS: 7 metadata-aware streams, 5 transactional balance changes, scoped create-only cloud backup and atomic validated local backup structure")
