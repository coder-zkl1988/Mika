package com.wangzan101.mika.chat.ui

import com.wangzan101.mika.enterprise.VisibleMessage
import kotlinx.serialization.json.Json
import org.junit.Assert.*
import org.junit.Test

class MobileSurfaceTest {
    @Test fun weatherIsReadOnlyAndValidatesTheTemperatureRange() {
        val weather = valid.replace(""""component":"Choice","title":"When?","options":["Morning","Afternoon"]""",
            """"component":"Weather","title":"Beijing","temperature":4,"low":-2,"high":8,"unit":"°C"""")
        val card = MobileCards.read(weather).cards.single()
        assertFalse(card.decision)
        assertTrue(card.plain.contains("4°C"))
        assertTrue(MobileCards.read(weather.replace("-2", "20")).cards.isEmpty())
    }

    private val valid = MobileCards.INSTRUCTIONS.substringAfter("Example:\n").substringBefore("\nUse a short")

    @Test fun protocolSurvivesHistoryAndPreservesTheVisibleAnswer() {
        val raw = "Pick a time\n\n" + valid
        val wire = Json.encodeToString(VisibleMessage.serializer(), VisibleMessage("assistant", raw))
        val parsed = MobileCards.read(Json.decodeFromString(VisibleMessage.serializer(), wire).text)
        val card = parsed.cards.single()
        assertEquals("Pick a time", parsed.prose)
        assertEquals(listOf("Morning", "Afternoon"), card.labels)
        assertEquals(setOf(1), card.selected(card.reply(setOf(1))))
        assertTrue(card.selected("different answer").isEmpty())
        assertFalse(parsed.plain.contains("surfaceId"))
    }

    @Test fun progressOnlyAppliesCompleteMonotonicEvents() {
        val start = "```a2ui\n" + """[{"version":"1.0","createSurface":{"surfaceId":"r","catalogId":"urn:iyoung:cards:1"}},{"version":"1.0","updateComponents":{"surfaceId":"r","components":[{"id":"root","component":"Progress","title":"Report","steps":["Read","Compare"],"completed":0}]}}"""
        val patch = """,{"version":"1.0","updateDataModel":{"surfaceId":"r","path":"/root/completed","value":1}}"""
        assertEquals(0, MobileCards.read(start + patch.take(25), true).cards.single().completed)
        assertEquals(1, MobileCards.read(start + patch, true).cards.single().completed)
        val full = start + patch + "]\n```"
        assertEquals(1, MobileCards.read(full).cards.single().completed)
        assertTrue(MobileCards.read(full.replace("completed\":0", "completed\":2")).cards.isEmpty())
        assertTrue(MobileCards.read(full.replace("value\":1", "value\":3")).cards.isEmpty())
    }

    @Test fun staleOrBusyCardsCannotOverwriteDrafts() {
        val current = ChatUi(exchanges = listOf(Exchange("request", emptyList(), ExchangeStatus.Done(valid, null), false)))
        assertTrue(current.canSendCardReply())
        assertFalse(current.copy(input = "draft").canSendCardReply())
        assertFalse(current.copy(composer = ComposerMode.Busy).canSendCardReply())
        assertFalse(current.copy(importing = true).canSendCardReply())
    }

    @Test fun incompleteOrForeignPayloadNeverRendersControls() {
        val partial = valid.dropLast(10)
        assertEquals("Text", MobileCards.read("Text\n" + partial, true).prose)
        for (bad in listOf(partial, "**text**", valid + "\npostscript", valid + "\n" + valid,
            valid.replace("Choice", "WebView"), valid.replace("1.0", "0.9"), valid.replace("Afternoon", "Morning"),
            valid.replace("plan", "../bad"), valid.replaceFirst("plan", "other"), valid.replace("cards:1", "foreign:1"),
            valid.replace("Morning", "a".repeat(32769)), valid.replace("\"options\"", "\"action\":\"launch\",\"options\""))) {
            assertEquals(MobileSurface(bad, emptyList()), MobileCards.read(bad))
        }
    }
}
