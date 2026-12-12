package com.f1zzen.zust

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class MasksTest {
    @Test
    fun builtinValid() {
        val text = File("src/main/assets/warp_masks.txt").readText()
        assertEquals(1, Warp.parseMasks(text).size)
    }

    @Test
    fun badMasksRejected() {
        for (m in listOf("", "<b 0xc7>\n", "<b 0xc7>\"", "<b 0xc7>: x", "<b 0xc7>{}", "<b 0xc>", "<r 1001>", "<x>", "<b 0xc7> <t>")) {
            assertFalse(m, Warp.validMask(m))
        }
        assertFalse(Warp.validMask("<b 0x${"ab".repeat(4000)}>"))
        assertTrue(Warp.validMask("<b 0xc7aB><r 1000><rc 5><rd 0><t><c>"))
    }

    @Test
    fun linesFiltered() {
        val text = "# x\nok|<t>|\nBad|<t>|\nyaml|<t>\"}|\nlong_name_over_twenty|<t>|\nwin|<c>|<t>\r\nthree|<t>|<t>|<t>\n"
        assertEquals(listOf("<t>" to "", "<c>" to "<t>"), Warp.parseMasks(text))
    }
}
