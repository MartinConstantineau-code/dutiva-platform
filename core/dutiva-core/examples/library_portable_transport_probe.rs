//! Disposable live probe for the portable Library transport. The Python
//! harness provisions the endpoint and pairing, then this binary exercises the
//! real Rust client transport: claim, registration, export inventory/usage,
//! rotation and post-rotation credential failure.

use dutiva_core::portable::{Portable, generate_device_credential, initial_session};
use dutiva_core::remote::Remote;

fn env(name: &str) -> String {
    std::env::var(name).unwrap_or_else(|_| panic!("missing {name}"))
}

fn main() {
    let endpoint = env("LIBRARY_PORTABLE_ENDPOINT");
    let pairing_secret = env("LIBRARY_PORTABLE_PAIRING_SECRET");
    let expected_member = env("LIBRARY_PORTABLE_MEMBER_ID");
    let device_id = uuid::Uuid::new_v4().hyphenated().to_string();
    let claim_id = uuid::Uuid::new_v4().hyphenated().to_string();
    let (credential, credential_hash) = generate_device_credential().unwrap();
    let portable = Portable::library(&endpoint).unwrap();
    let member = portable
        .claim_pairing(&pairing_secret, &device_id, &credential_hash, &claim_id)
        .unwrap();
    assert_eq!(member, expected_member);

    let session =
        initial_session(&member, &device_id, "portable-transport-probe", &credential).unwrap();
    // Forty zero bytes is envelope-shaped canonical base64 for the transport
    // probe; cryptographic label validation is shelf-orchestration evidence,
    // not something this low-level probe fabricates.
    let label = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA==";
    portable
        .library_register_device(&session.access_token, &member, &device_id, label)
        .unwrap();

    let devices = portable
        .library_devices(&session.access_token, Some(&device_id), None)
        .unwrap();
    assert_eq!(devices.len(), 1);
    let usage = portable
        .library_hosted_usage(&session.access_token, Some(&device_id))
        .unwrap();
    assert!(usage.allowance_bytes > 0);

    let renewed = portable.refresh(&session.refresh_token).unwrap();
    assert_ne!(renewed.access_token, session.access_token);
    portable
        .library_hosted_usage(&renewed.access_token, Some(&device_id))
        .unwrap();
    let old = portable.library_hosted_usage(&session.access_token, Some(&device_id));
    assert!(matches!(old, Err(dutiva_core::CoreError::SignedOut)));
    println!("library portable transport probe passed");
}
