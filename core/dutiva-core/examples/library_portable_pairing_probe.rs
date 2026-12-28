//! Live high-level pairing/registration probe for a disposable portable
//! Library endpoint. Run through `tool/library_portable_client_probe.py`;
//! never point it at real member data.

use dutiva_core::LibraryCore;
use dutiva_types::shelf::ShelfItem;
use std::collections::HashMap;

type Files = HashMap<String, Vec<u8>>;

fn keep(core: &LibraryCore, name: &str, bytes: &[u8], files: &mut Files) -> ShelfItem {
    let import = core
        .shelf_import_begin(name, bytes.len() as u64, bytes)
        .unwrap();
    for f in core.shelf_import_chunk(&import.id, 0, bytes).unwrap() {
        files.insert(f.name, f.bytes);
    }
    for f in core.shelf_import_flush(&import.id).unwrap() {
        files.insert(f.name, f.bytes);
    }
    core.shelf_import_finish(&import.id).unwrap()
}

fn sync_out(core: &LibraryCore, files: &Files) {
    for job in core.library_hosted_uploads().unwrap() {
        for name in job.chunks {
            if let Some(bytes) = files.get(&name) {
                core.library_hosted_put(&job.item_id, &name, bytes, true)
                    .unwrap();
            } else {
                assert!(
                    core.library_hosted_complete_present(&job.item_id, &name)
                        .unwrap()
                );
            }
        }
    }
    core.library_hosted_commit_uploads().unwrap();
    core.library_sync_metadata().unwrap();
}

fn env(name: &str) -> String {
    std::env::var(name).unwrap_or_else(|_| panic!("missing {name}"))
}

#[allow(clippy::too_many_lines)] // one linear disposable-endpoint evidence script
fn main() {
    let endpoint = env("LIBRARY_PORTABLE_ENDPOINT");
    let pairing_secret = env("LIBRARY_PORTABLE_PAIRING_SECRET");
    let recovery_pairing_secret = env("LIBRARY_PORTABLE_SECOND_PAIRING_SECRET");
    let expected_member = env("LIBRARY_PORTABLE_MEMBER_ID");
    let admin_url = env("LIBRARY_PG_ADMIN_URL");

    let directory = std::env::temp_dir().join(format!(
        "dutiva-library-portable-pairing-{}",
        uuid::Uuid::new_v4()
    ));
    std::fs::create_dir_all(&directory).unwrap();
    let db_path = directory.join("library.db");
    let store_key = [3; 32];
    let library_key = [7; 32];
    let core = LibraryCore::open_portable(&db_path, &store_key, &library_key, &endpoint).unwrap();
    core.library_pair_portable(&pairing_secret).unwrap();
    let device = core
        .library_register_device("portable pairing probe")
        .unwrap();
    assert!(uuid::Uuid::parse_str(&device).is_ok());
    assert_eq!(
        core.signed_in_email().unwrap().as_deref(),
        Some(endpoint.as_str())
    );
    let registration = core.library_device_registration().unwrap().unwrap();
    assert!(registration.registered);
    assert_eq!(registration.id, device);
    let devices = core.library_devices().unwrap();
    assert!(
        devices
            .iter()
            .any(|row| row.id == device && row.label == "portable pairing probe")
    );
    let usage = core.library_hosted_usage().unwrap();
    assert!(usage.allowance_bytes > 0);

    let original = b"portable recovery placement plaintext\n".repeat(8);
    let mut files = Files::new();
    let item = keep(&core, "recovery-placement.txt", &original, &mut files);
    core.shelf_set_place(&item.id, "synced").unwrap();
    sync_out(&core, &files);
    assert_eq!(core.shelf_item(&item.id).unwrap().unwrap().place, "synced");

    drop(core);
    let reopened =
        LibraryCore::open_portable(&db_path, &store_key, &library_key, &endpoint).unwrap();
    let registration = reopened.library_device_registration().unwrap().unwrap();
    assert!(registration.registered);
    assert_eq!(registration.id, device);
    assert!(
        reopened
            .library_devices()
            .unwrap()
            .iter()
            .any(|row| row.id == device)
    );
    drop(reopened);

    // The probe fixture asserts the member id it provisioned through the
    // endpoint-specific control hook; the high-level API deliberately does
    // not expose it again. Keep the input load-bearing so a misconfigured
    // probe cannot silently pass against the wrong member.
    assert!(uuid::Uuid::parse_str(&expected_member).is_ok());

    // Expire the first credential at the endpoint, then prove the client
    // clears endpoint access and recovers with a fresh pairing as a
    // replacement device identity. This is disposable-fixture evidence only;
    // production deployments must not expose the admin URL to clients.
    let expire = std::process::Command::new("psql")
        .arg(&admin_url)
        .arg("-v")
        .arg("ON_ERROR_STOP=1")
        .arg("-qAt")
        .arg("-c")
        .arg(format!(
            "update public.library_portable_credentials set expires_at = now() - interval '1 second' where user_id = '{expected_member}' and device_id = '{device}'"
        ))
        .output()
        .unwrap();
    assert!(
        expire.status.success(),
        "credential expiry fixture failed: {}",
        String::from_utf8_lossy(&expire.stderr)
    );
    let recovered =
        LibraryCore::open_portable(&db_path, &store_key, &library_key, &endpoint).unwrap();
    assert!(recovered.library_devices().is_err());
    assert_eq!(recovered.signed_in_email().unwrap(), None);

    recovered
        .library_pair_portable(&recovery_pairing_secret)
        .unwrap();
    let recovery_registration = recovered.library_device_registration().unwrap();
    assert!(recovery_registration.is_none());
    let replacement = recovered
        .library_register_device("portable pairing probe")
        .unwrap();
    assert_ne!(replacement, device);
    let devices = recovered.library_devices().unwrap();
    assert!(devices.iter().any(|row| row.id == device && !row.revoked));
    assert!(
        devices
            .iter()
            .any(|row| row.id == replacement && !row.revoked)
    );
    recovered.library_revoke_device(&device).unwrap();
    let devices = recovered.library_devices().unwrap();
    assert!(devices.iter().any(|row| row.id == device && row.revoked));
    assert!(
        devices
            .iter()
            .any(|row| row.id == replacement && !row.revoked)
    );
    assert!(recovered.library_sync_metadata().is_ok());
    assert_eq!(
        recovered.shelf_item(&item.id).unwrap().unwrap().place,
        "synced"
    );
    drop(recovered);

    let _ = std::fs::remove_dir_all(directory);
    println!("library portable pairing/recovery probe passed");
}
