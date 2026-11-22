// June's model (Pocket TTS: config, weights, tokenizer),
// delivered by Google Play on demand (ADR-0004, amendment of 2026-11-14):
// never in the app's own download, fetched only when the member turns
// Mira's voice on. The files are not in git: tool/june_packs.dart copies
// a tool/pocket_voice --out set here, hash-checked against approved.rs.
plugins {
    id("com.android.asset-pack")
}

assetPack {
    packName.set("june_model")
    dynamicDelivery {
        deliveryType.set("on-demand")
    }
}
