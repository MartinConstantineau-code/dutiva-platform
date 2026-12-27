package com.example.data.sync

import com.example.data.local.LocalFinanceStore

private val testDeviceIdentities = mutableMapOf<String, DosyncDeviceIdentity>()

internal fun testDeviceIdentity(deviceId: String): DosyncDeviceIdentity = synchronized(testDeviceIdentities) {
    testDeviceIdentities.getOrPut(deviceId) { DosyncDeviceCrypto.generateIdentity(deviceId) }
}

internal fun testDosyncEngine(
    store: LocalFinanceStore,
    transport: SyncObjectTransport,
    vaultKey: ByteArray,
    deviceId: String,
    vaultOwnerId: String? = null,
): DosyncEngine = DosyncEngine(
    store = store,
    transport = transport,
    vaultKey = vaultKey,
    deviceId = deviceId,
    vaultOwnerId = vaultOwnerId,
    deviceIdentity = testDeviceIdentity(deviceId),
)
