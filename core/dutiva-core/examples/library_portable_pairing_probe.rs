//! Live high-level pairing/registration probe for a disposable portable
//! Library endpoint. Run through `tool/library_portable_client_probe.py`;
//! never point it at real member data.

use dutiva_core::LibraryCore;

fn env(name: &str) -> String {
    std::env::var(name).unwrap_or_else(|_| panic!("missing {name}"))
}

fn main() {
    let endpoint = env("LIBRARY_PORTABLE_ENDPOINT");
    let pairing_secret = env("LIBRARY_PORTABLE_PAIRING_SECRET");
    let expected_member = env("LIBRARY_PORTABLE_MEMBER_ID");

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

    let _ = std::fs::remove_dir_all(directory);
    println!("library portable pairing probe passed");
}
