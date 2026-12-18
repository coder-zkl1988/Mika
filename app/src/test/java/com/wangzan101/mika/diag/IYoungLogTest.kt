package com.wangzan101.mika.diag

import java.io.File
import java.nio.file.Files
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class IYoungLogTest {
    private val files = Files.createTempDirectory("files").toFile()
    private val forwarded = mutableListOf<String>()

    @Before fun setUp() {
        IYoungLog.clearForTest()
        IYoungLog.logcat = { level, tag, msg, _ -> forwarded += "$level/$tag: $msg" }
    }

    @After fun tearDown() = IYoungLog.clearForTest()

    /** 照常转给 logcat,同时留在环里;满了丢最旧的。 */
    @Test fun keepsTheNewestEntriesAndStillForwards() {
        repeat(IYoungLog.CAPACITY + 10) { IYoungLog.w("T", "#$it") }
        IYoungLog.e("T", "bad", IllegalStateException("boom"))
        val recent = IYoungLog.recent()
        assertEquals(IYoungLog.CAPACITY, recent.size)
        assertTrue(recent.first(), recent.first().endsWith("W/T: #11"))
        assertTrue(recent.last(), recent.last().contains("E/T: bad | java.lang.IllegalStateException: boom"))
        assertEquals("E/T: bad", forwarded.last())
    }

    /** 落到 files/logs/recent.log;下个进程起来时上次的那份改名成 previous.log。 */
    @Test fun flushWritesRecentAndInitKeepsThePreviousRun() {
        IYoungLog.init(files)
        IYoungLog.w("T", "before crash")
        IYoungLog.flush()
        val logs = File(files, IYoungLog.DIR)
        assertTrue(File(logs, IYoungLog.RECENT).readText().contains("before crash"))
        IYoungLog.init(files)
        assertTrue(File(logs, IYoungLog.PREVIOUS).readText().contains("before crash"))
        assertTrue(IYoungLog.files().any { it.name == IYoungLog.PREVIOUS })
    }
}
