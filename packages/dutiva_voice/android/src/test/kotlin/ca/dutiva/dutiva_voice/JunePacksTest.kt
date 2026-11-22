package ca.dutiva.dutiva_voice

import com.google.android.play.core.assetpacks.model.AssetPackStatus
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test

class JunePacksTest {
    private fun state(vararg s: Int) = JunePacks.state(s.toList())

    @Test
    fun bothPacksMakeOneState() {
        assertEquals("ready", state(AssetPackStatus.COMPLETED, AssetPackStatus.COMPLETED))
        assertEquals("downloading", state(AssetPackStatus.COMPLETED, AssetPackStatus.DOWNLOADING))
        assertEquals("downloading", state(AssetPackStatus.PENDING, AssetPackStatus.NOT_INSTALLED))
        assertEquals("absent", state(AssetPackStatus.NOT_INSTALLED, AssetPackStatus.NOT_INSTALLED))
        assertEquals("absent", state(AssetPackStatus.CANCELED, AssetPackStatus.COMPLETED))
    }

    @Test
    fun whatNeedsTheMemberComesFirst() {
        assertEquals("failed", state(AssetPackStatus.FAILED, AssetPackStatus.WAITING_FOR_WIFI))
        assertEquals("wifi", state(AssetPackStatus.WAITING_FOR_WIFI, AssetPackStatus.DOWNLOADING))
        assertEquals(
            "confirm",
            state(AssetPackStatus.REQUIRES_USER_CONFIRMATION, AssetPackStatus.COMPLETED),
        )
    }

    @Test
    fun theFilesSplitModelAndVoice() {
        assertEquals(listOf("june_model", "june_voice"), JunePacks.PACKS)
        assertEquals(listOf("june-pocket.safetensors"), JunePacks.FILES["june_voice"])
    }
}
