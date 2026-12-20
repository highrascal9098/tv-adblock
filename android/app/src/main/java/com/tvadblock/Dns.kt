package com.tvadblock

/**
 * Just enough DNS wire format to read the first question and craft a minimal
 * error reply. Anything that does not parse is left alone and forwarded
 * untouched.
 */
object Dns {

    class Query(val name: String, val questionEnd: Int)

    fun parseQuery(message: ByteArray): Query? {
        if (message.size < 12) return null
        val questionCount = u16(message, 4)
        if (questionCount < 1) return null

        var position = 12
        val name = StringBuilder()

        while (true) {
            if (position >= message.size) return null
            val labelLength = message[position].toInt() and 0xFF
            position++
            if (labelLength == 0) break
            // Compression pointers are not expected in the question section.
            if ((labelLength and 0xC0) != 0) return null
            if (position + labelLength > message.size) return null

            if (name.isNotEmpty()) name.append('.')
            name.append(String(message, position, labelLength, Charsets.US_ASCII))
            position += labelLength
            if (name.length > 253) return null
        }

        if (position + 4 > message.size) return null
        return Query(name.toString().lowercase(), position + 4)
    }

    fun buildErrorResponse(query: ByteArray, questionEnd: Int, rcode: Int): ByteArray {
        val end = questionEnd.coerceIn(12, query.size)
        val response = ByteArray(end)
        System.arraycopy(query, 0, response, 0, end)

        val queryFlags = u16(query, 2)
        val flags = 0x8000 or (queryFlags and 0x0100) or 0x0080 or (rcode and 0x0F)
        writeU16(response, 2, flags)
        writeU16(response, 4, 1) // Echo the single question.
        writeU16(response, 6, 0)
        writeU16(response, 8, 0)
        writeU16(response, 10, 0)
        return response
    }

    private fun u16(data: ByteArray, offset: Int): Int =
        ((data[offset].toInt() and 0xFF) shl 8) or (data[offset + 1].toInt() and 0xFF)

    private fun writeU16(data: ByteArray, offset: Int, value: Int) {
        data[offset] = ((value ushr 8) and 0xFF).toByte()
        data[offset + 1] = (value and 0xFF).toByte()
    }
}
