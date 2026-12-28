//! Live two-device interactive-sync probe for a disposable portable Library
//! endpoint. Run through `tool/library_portable_client_probe.py`; never point
//! it at real member data.

use dutiva_core::LibraryCore;
use dutiva_types::shelf::{ShelfEdit, ShelfItem};
use std::collections::HashMap;
use std::path::{Path, PathBuf};

fn env(name: &str) -> String {
    std::env::var(name).unwrap_or_else(|_| panic!("missing {name}"))
}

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

fn open_vault(directory: &str, endpoint: &str) -> (PathBuf, LibraryCore) {
    let root = std::env::temp_dir().join(format!(
        "dutiva-library-portable-sync-{directory}-{}",
        uuid::Uuid::new_v4()
    ));
    std::fs::create_dir_all(&root).unwrap();
    let path = root.join("library.db");
    let core = LibraryCore::open_portable(&path, &[3; 32], &[7; 32], endpoint).unwrap();
    (root, core)
}

fn reopen(root: &Path, endpoint: &str) -> LibraryCore {
    LibraryCore::open_portable(&root.join("library.db"), &[3; 32], &[7; 32], endpoint).unwrap()
}

fn read_back(core: &LibraryCore, item_id: &str, files: &Files) -> Vec<u8> {
    let mut out = Vec::new();
    for (index, piece) in core.shelf_pieces(item_id).unwrap().iter().enumerate() {
        let file = &files[&piece.file];
        let at = usize::try_from(piece.offset).unwrap();
        let length = usize::try_from(piece.length).unwrap();
        let sealed = if piece.length == 0 {
            &file[..]
        } else {
            &file[at..at + length]
        };
        out.extend(
            core.shelf_open_piece(item_id, u32::try_from(index).unwrap(), sealed)
                .unwrap(),
        );
    }
    out
}

fn main() {
    let endpoint = env("LIBRARY_PORTABLE_ENDPOINT");
    let first_pairing = env("LIBRARY_PORTABLE_PAIRING_SECRET");
    let second_pairing = env("LIBRARY_PORTABLE_SECOND_PAIRING_SECRET");

    let (first_root, first) = open_vault("first", &endpoint);
    first.library_pair_portable(&first_pairing).unwrap();
    let first_device = first.library_register_device("first probe device").unwrap();

    let (second_root, second) = open_vault("second", &endpoint);
    second.library_pair_portable(&second_pairing).unwrap();
    let second_device = second
        .library_register_device("second probe device")
        .unwrap();
    assert_ne!(first_device, second_device);

    let original = b"portable interactive sync end-to-end plaintext\n".repeat(160);
    let mut first_files = Files::new();
    let item = keep(&first, "interactive.txt", &original, &mut first_files);
    first.shelf_set_place(&item.id, "synced").unwrap();
    let initial_jobs = first.library_hosted_uploads().unwrap();
    assert_eq!(initial_jobs.len(), 1);

    // Restarting between manifest preparation and byte upload must continue the
    // same durable upload operation instead of conflicting with itself.
    drop(first);
    let first = reopen(&first_root, &endpoint);
    let retry_jobs = first.library_hosted_uploads().unwrap();
    assert_eq!(retry_jobs.len(), initial_jobs.len());
    for (retry, initial) in retry_jobs.iter().zip(&initial_jobs) {
        assert_eq!(retry.item_id, initial.item_id);
        assert_eq!(retry.chunks, initial.chunks);
    }
    sync_out(&first, &first_files);

    // Restarting the receiver after credential-bound registration likewise
    // resumes endpoint access without pairing or registering again.
    drop(second);
    let second = reopen(&second_root, &endpoint);
    assert_eq!(second.library_devices().unwrap().len(), 2);
    let pulled = second.library_sync_metadata().unwrap();
    assert!(pulled.pulled > 0);
    let remote = second.shelf_item(&item.id).unwrap().unwrap();
    assert_eq!(remote.title, item.title);
    assert_eq!(remote.place, "synced");

    let mut second_files = Files::new();
    for piece in second.shelf_pieces(&item.id).unwrap() {
        let bytes = second
            .library_hosted_download(&item.id, &piece.file)
            .unwrap();
        second
            .library_hosted_downloaded(&item.id, &piece.file, &bytes)
            .unwrap();
        second_files.insert(piece.file, bytes);
    }
    assert_eq!(read_back(&second, &item.id, &second_files), original);

    second
        .shelf_update(
            &item.id,
            ShelfEdit {
                title: "interactive renamed".into(),
                tags: Vec::new(),
                notes: String::new(),
                author: None,
            },
        )
        .unwrap();
    sync_out(&second, &second_files);
    first.library_sync_metadata().unwrap();
    assert_eq!(
        first.shelf_item(&item.id).unwrap().unwrap().title,
        "interactive renamed"
    );

    first.library_revoke_device(&second_device).unwrap();
    assert!(second.library_sync_metadata().is_err());
    let devices = first.library_devices().unwrap();
    assert!(
        devices
            .iter()
            .any(|device| device.id == second_device && device.revoked)
    );

    drop(first);
    drop(second);
    let _ = std::fs::remove_dir_all(first_root);
    let _ = std::fs::remove_dir_all(second_root);
    println!("library portable interactive sync probe passed");
}
