package com.wangzan101.mika.device

import com.wangzan101.mika.core.device.adb.AdbIdentity
import kotlinx.serialization.json.*
import org.junit.Assert.*
import org.junit.Test
import java.security.cert.CertificateException

class DeviceProtocolTest {
    private val ticket = "b".repeat(64)
    private val pin = "a".repeat(64)
    private val host = DesktopAddress.parse("10.0.0.1:8443#" + pin)!!
    private val offer = packet("offer", "name" to "Desktop", "ticket" to ticket, "pin" to pin)

    @Test fun onlyThePinnedLeafCanAuthenticateTheDesktop() {
        val desktop = AdbIdentity.generate("desktop").certificate
        val other = AdbIdentity.generate("other").certificate
        val trust = DesktopCertificateTrust(digest(desktop.encoded))
        trust.checkServerTrusted(arrayOf(desktop), "RSA")
        assertThrows(CertificateException::class.java) { trust.checkServerTrusted(emptyArray(), "RSA") }
        assertThrows(CertificateException::class.java) { trust.checkServerTrusted(arrayOf(other, desktop), "RSA") }
        assertThrows(CertificateException::class.java) { trust.checkClientTrusted(arrayOf(desktop), "RSA") }
    }

    @Test fun onlyPrivateAddressesWithFullPin() {
        for (ip in listOf("127.0.0.1", "10.10.10.999", "10.01.0.2", "192.0.2.1", "172.32.1.1", "server.example")) {
            assertNull(DesktopAddress.parse("$ip:8443#$pin"))
        }
        assertNull(DeviceSession.offer(offer, host.copy(pin = ticket)))
        assertNotNull(DeviceSession.offer(offer, host))
    }
    @Test fun bothApprovalsAndDuplicateMessages() {
        val peer = DeviceSession.offer(offer, host)!!
        val msg = packet("message", "id" to "one", "text" to "hello", "ticket" to ticket)
        assertEquals("waiting", peer.exchange(msg, false).second.field("type"))
        val approved = peer.copy(accepted = true)
        assertFalse(approved.exchange(packet("connected", "ticket" to ticket), false).first!!.connected)
        val active = approved.exchange(packet("connected"), true).first!!
        assertTrue(active.connected)
        val once = active.exchange(msg, false).first!!
        assertEquals(1, once.exchange(msg, true).first!!.messages.size)
        assertEquals("denied", once.exchange(packet("disconnect"), false).second.field("type"))
        assertNull(once.exchange(packet("disconnect", "ticket" to ticket), false).first)
    }
}
