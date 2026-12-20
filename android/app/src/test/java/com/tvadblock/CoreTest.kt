package com.tvadblock

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayOutputStream

/**
 * Pure-JVM tests for the parts that can silently break ad blocking:
 * blocklist parsing/matching, DNS question parsing, error replies and
 * IPv4/UDP packet construction (including checksums).
 */
class CoreTest {

    // ---- blocklist ----------------------------------------------------------

    @Test
    fun parsesHostsLinesAndMatchesSubdomains() {
        Blocklist.loadLines(
            listOf(
                "# comment",
                "",
                "0.0.0.0 ads.example.com",
                "127.0.0.1 tracker.example.org # inline comment",
                "||adguard-style.example.net^",
                "plain.example.io",
                "0.0.0.0 0.0.0.0",
                "0.0.0.0 localhost",
                "::1 localhost",
                "0.0.0.0 GOOD.Example.COM.",
                "this is not a valid hosts line",
                "0.0.0.0 *.wildcard.example"
            )
        )

        assertTrue(Blocklist.isBlocked("ads.example.com"))
        assertTrue(Blocklist.isBlocked("sub.ads.example.com"))
        assertTrue(Blocklist.isBlocked("TRACKER.example.org"))
        assertTrue(Blocklist.isBlocked("adguard-style.example.net"))
        assertTrue(Blocklist.isBlocked("plain.example.io"))
        assertTrue(Blocklist.isBlocked("good.example.com"))
        assertTrue(Blocklist.isBlocked("a.b.good.example.com"))

        assertFalse("parent domain must not be blocked by a child entry", Blocklist.isBlocked("example.com"))
        assertFalse(Blocklist.isBlocked("notads.example.com"))
        assertFalse(Blocklist.isBlocked("com"))
        assertFalse(Blocklist.isBlocked(""))

        assertEquals(5, Blocklist.size())
    }

    // ---- DNS ----------------------------------------------------------------

    @Test
    fun parsesDnsQuestionAndLowercasesIt() {
        val query = dnsQuery("Ads.Example.COM")
        val parsed = Dns.parseQuery(query)
        assertNotNull(parsed)
        assertEquals("ads.example.com", parsed!!.name)
        assertEquals(query.size, parsed.questionEnd)
    }

    @Test
    fun buildsNxdomainReplyEchoingQuestion() {
        val query = dnsQuery("ads.example.com")
        val parsed = Dns.parseQuery(query)!!
        val reply = Dns.buildErrorResponse(query, parsed.questionEnd, 3)

        assertEquals(query.size, reply.size)
        assertEquals(0x12, reply[0].toInt() and 0xFF)
        assertEquals(0x34, reply[1].toInt() and 0xFF)
        // QR=1, RD copied from query, RA=1, RCODE=3 (NXDOMAIN)
        assertEquals(0x81, reply[2].toInt() and 0xFF)
        assertEquals(0x83, reply[3].toInt() and 0xFF)
        assertEquals(1, u16(reply, 4)) // QDCOUNT
        assertEquals(0, u16(reply, 6)) // ANCOUNT
        assertEquals(0, u16(reply, 8)) // NSCOUNT
        assertEquals(0, u16(reply, 10)) // ARCOUNT

        val questionEcho = query.copyOfRange(12, query.size)
        assertTrue(questionEcho.contentEquals(reply.copyOfRange(12, reply.size)))
    }

    @Test
    fun malformedDnsIsRejectedWithoutThrowing() {
        assertNull(Dns.parseQuery(ByteArray(5)))
        assertNull(Dns.parseQuery(ByteArray(12))) // zero questions
        // compression pointer in a question label: not expected, must be refused
        assertNull(Dns.parseQuery(byteArrayOf(0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0xC0.toByte(), 12)))
        // label longer than the packet
        assertNull(Dns.parseQuery(byteArrayOf(0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 63, 1)))
    }

    // ---- IPv4 / UDP ---------------------------------------------------------

    @Test
    fun malformedIpv4IsRejectedWithoutThrowing() {
        assertNull(Ipv4.parse(ByteArray(19)))
        assertNull(Ipv4.parse(ByteArray(20))) // version 0
        val short = Ipv4.buildUdp(
            byteArrayOf(0x0a, 0x6f, 0xde.toByte(), 0x01),
            byteArrayOf(0x0a, 0x6f, 0xde.toByte(), 0x02),
            40000, 53,
            dnsQuery("x.test")
        )
        assertNull(Ipv4.parse(short.copyOfRange(0, 10)))
        // total-length field larger than the buffer
        val lying = short.copyOf()
        lying[2] = 0x7F
        lying[3] = (0xFF.toByte())
        assertNull(Ipv4.parse(lying))
    }

    @Test
    fun buildsValidIpv4UdpQueryAndRoundTripsIt() {
        val payload = dnsQuery("ads.example.com")
        val packet = Ipv4.buildUdp(
            srcAddress = byteArrayOf(0x0a, 0x6f, 0xde.toByte(), 0x01),
            dstAddress = byteArrayOf(0x0a, 0x6f, 0xde.toByte(), 0x02),
            srcPort = 40000,
            dstPort = 53,
            payload = payload
        )

        // Header checksum verifies: ones-complement sum of the 20-byte header is 0xFFFF.
        assertEquals(0xFFFF, onesComplementSum(packet, 0, 20))

        // UDP checksum verifies over pseudo-header + UDP segment.
        val udpLength = packet.size - 20
        val pseudo = ByteArray(12 + udpLength)
        System.arraycopy(packet, 12, pseudo, 0, 8) // src + dst addresses
        pseudo[8] = 0
        pseudo[9] = 17
        pseudo[10] = ((udpLength shr 8) and 0xFF).toByte()
        pseudo[11] = (udpLength and 0xFF).toByte()
        System.arraycopy(packet, 20, pseudo, 12, udpLength)
        assertEquals(0xFFFF, onesComplementSum(pseudo, 0, pseudo.size))

        val parsed = Ipv4.parse(packet)
        assertNotNull(parsed)
        assertEquals(17, parsed!!.protocol)
        assertEquals(53, parsed.udp!!.dstPort)
        assertEquals(40000, parsed.udp!!.srcPort)
        assertTrue(payload.contentEquals(parsed.udp!!.payload))
        assertTrue(byteArrayOf(0x0a, 0x6f, 0xde.toByte(), 0x01).contentEquals(parsed.srcAddress))
        assertTrue(byteArrayOf(0x0a, 0x6f, 0xde.toByte(), 0x02).contentEquals(parsed.dstAddress))
    }

    // ---- helpers ------------------------------------------------------------

    private fun dnsQuery(name: String, qtype: Int = 1): ByteArray {
        val out = ByteArrayOutputStream()
        out.write(0x12); out.write(0x34) // ID
        out.write(0x01); out.write(0x00) // RD
        out.write(0x00); out.write(0x01) // QDCOUNT
        repeat(6) { out.write(0) } // AN/NS/AR

        for (label in name.split('.')) {
            val bytes = label.toByteArray(Charsets.US_ASCII)
            out.write(bytes.size)
            out.write(bytes)
        }
        out.write(0)
        out.write((qtype shr 8) and 0xFF); out.write(qtype and 0xFF)
        out.write(0); out.write(1) // QCLASS IN
        return out.toByteArray()
    }

    private fun u16(data: ByteArray, offset: Int): Int =
        ((data[offset].toInt() and 0xFF) shl 8) or (data[offset + 1].toInt() and 0xFF)

    private fun onesComplementSum(data: ByteArray, offset: Int, length: Int): Int {
        var sum = 0
        var i = offset
        val end = offset + length
        while (i + 1 < end) {
            sum += ((data[i].toInt() and 0xFF) shl 8) or (data[i + 1].toInt() and 0xFF)
            i += 2
        }
        if (i < end) sum += (data[i].toInt() and 0xFF) shl 8
        while ((sum ushr 16) != 0) sum = (sum and 0xFFFF) + (sum ushr 16)
        return sum
    }
}
