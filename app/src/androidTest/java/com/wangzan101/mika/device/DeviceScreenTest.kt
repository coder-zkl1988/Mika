package com.wangzan101.mika.device

import com.wangzan101.mika.device.ui.DeviceScreen
import android.os.Build
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.wangzan101.mika.ChineseUi
import com.wangzan101.mika.IYoungApp
import org.junit.*
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class DeviceScreenTest {
    @get:Rule(order = Int.MIN_VALUE) val chinese = ChineseUi()
    @get:Rule val compose = createComposeRule()
    @Test fun manualAddressRequiresFullPin() {
        val link = (InstrumentationRegistry.getInstrumentation().targetContext.applicationContext as IYoungApp).deviceLink
        compose.setContent { DeviceScreen {} }
        try {
            compose.onNodeWithTag("device-scan").assertIsDisplayed()
            compose.onNodeWithTag("device-enable").performClick()
            compose.onNodeWithTag("device-address").assertDoesNotExist()
            compose.onNodeWithTag("device-manual").performScrollTo().performClick()
            compose.onNodeWithTag("device-address").performTextInput("192.168.1.9:9090")
            compose.onNodeWithTag("device-connect").assertIsNotEnabled()
            compose.onNodeWithTag("device-address").performTextInput("#" + "a".repeat(64))
            compose.onNodeWithTag("device-connect").assertIsEnabled()
        } finally { compose.runOnIdle { link.disable() } }
    }
}
