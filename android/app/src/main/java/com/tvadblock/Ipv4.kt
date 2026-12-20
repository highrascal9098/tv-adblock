package com.tvadblock

/**
 * Minimal IPv4/UDP reader and writer.
 *
 * The tunnel only ever carries DNS queries aimed at one virtual resolver, so
 * this deliberately handles just that one protocol instead of pretending to
 * be a general-purpose IP stack.
 */
object Ipv4 {

    class Udp(val srcPort: Int, val dstPort: Int, val payload: ByteArray)

    class Packet(
        val protocol: Int,
        val srcAddress: ByteArray,
        val dstAddress: ByteArray,
        val udp: Udp?
    )

    fun parse(data: ByteArray): Packet? {
        if (data.size < 20) return null

        val versionAndHeaderLength = data[0].toInt() and 0xFF
        if ((versionAndHeaderLength ushr 4) != 4) return null

        val headerLength = (versionAndHeaderLength and 0x0F) * 4
        if (headerLength < 20 || data.size < headerLength) return null

        val totalLength = readU16(data, 2)
        if (totalLength < headerLength || totalLength > data.size) return null

        val protocol = data[9].toInt() and 0xFF
        val src = data.copyOfRange(12, 16)
        val dst = data.copyOfRange(16, 20)

        if (protocol != PROTOCOL_UDP || data.size < headerLength + 8) {
            return Packet(protocol, src, dst, null)
        }

        val srcPort = readU16(data, headerLength)
        val dstPort = readU16(data, headerLength + 2)
        val udpLength = readU16(data, headerLength + 4)
        val payloadStart = headerLength + 8
        val payloadEnd = minOf(headerLength + udpLength, totalLength)
        if (payloadEnd < payloadStart) return Packet(protocol, src, dst, null)

        return Packet(
            protocol,
            src,
            dst,
            Udp(srcPort, dstPort, data.copyOfRange(payloadStart, payloadEnd))
        )
    }

    fun buildUdp(
        srcAddress: ByteArray,
        dstAddress: ByteArray,
        srcPort: Int,
        dstPort: Int,
        payload: ByteArray
    ): ByteArray {
        val udpLength = 8 + payload.size
        val totalLength = 20 + udpLength
        val packet = ByteArray(totalLength)

        packet[0] = 0x45
        writeU16(packet, 2, totalLength)
        writeU16(packet, 4, 0)
        packet[6] = 0x40 // Don't fragment.
        packet[7] = 0
        packet[8] = 64 // TTL.
        packet[9] = PROTOCOL_UDP.toByte()
        System.arraycopy(srcAddress, 0, packet, 12, 4)
        System.arraycopy(dstAddress, 0, packet, 16, 4)
        writeU16(packet, 10, checksum(packet, 0, 20))

        val udpOffset = 20
        writeU16(packet, udpOffset, srcPort)
        writeU16(packet, udpOffset + 2, dstPort)
        writeU16(packet, udpOffset + 4, udpLength)
        writeU16(packet, udpOffset + 6, 0)
        System.arraycopy(payload, 0, packet, udpOffset + 8, payload.size)

        // UDP checksum needs a pseudo-header: src, dst, zero, protocol, length.
        val pseudo = ByteArray(12 + udpLength)
        System.arraycopy(srcAddress, 0, pseudo, 0, 4)
        System.arraycopy(dstAddress, 0, pseudo, 4, 4)
        pseudo[8] = 0
        pseudo[9] = PROTOCOL_UDP.toByte()
        writeU16(pseudo, 10, udpLength)
        System.arraycopy(packet, udpOffset, pseudo, 12, udpLength)

        var udpChecksum = checksum(pseudo, 0, pseudo.size)
        if (udpChecksum == 0) udpChecksum = 0xFFFF
        writeU16(packet, udpOffset + 6, udpChecksum)

        return packet
    }

    private fun readU16(data: ByteArray, offset: Int): Int =
        ((data[offset].toInt() and 0xFF) shl 8) or (data[offset + 1].toInt() and 0xFF)

    private fun writeU16(data: ByteArray, offset: Int, value: Int) {
        data[offset] = ((value ushr 8) and 0xFF).toByte()
        data[offset + 1] = (value and 0xFF).toByte()
    }

    private fun checksum(data: ByteArray, offset: Int, length: Int): Int {
        var sum = 0L
        var i = offset
        val end = offset + length
        while (i + 1 < end) {
            sum += ((data[i].toInt() and 0xFF) shl 8) or (data[i + 1].toInt() and 0xFF)
            i += 2
        }
        if (i < end) sum += (data[i].toInt() and 0xFF) shl 8
        while ((sum ushr 16) != 0L) {
            sum = (sum and 0xFFFF) + (sum ushr 16)
        }
        return (sum.inv() and 0xFFFF).toInt()
    }

    private const val PROTOCOL_UDP = 17
}
