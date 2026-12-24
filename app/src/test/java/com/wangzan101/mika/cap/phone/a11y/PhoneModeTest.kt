package com.wangzan101.mika.cap.phone.a11y

import org.junit.Assert.assertEquals
import org.junit.Test

class PhoneModeTest {
    @Test fun foregroundIsOnlyTheDefaultForANeverConfiguredHandset() {
        for (ready in listOf(false, true)) for (paired in listOf(false, true)) for (enhanced in listOf(false, true)) {
            assertEquals(!ready && !paired && !enhanced, PhoneMode.Auto.useForeground(ready, paired, enhanced))
            assertEquals(true, PhoneMode.Foreground.useForeground(ready, paired, enhanced))
            assertEquals(false, PhoneMode.Enhanced.useForeground(ready, paired, enhanced))
        }
    }
}
