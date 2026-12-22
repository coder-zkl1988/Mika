package com.wangzan101.mika.device

import android.annotation.SuppressLint
import android.webkit.JavascriptInterface
import android.webkit.WebView
import androidx.activity.ComponentActivity
import androidx.test.ext.junit.rules.ActivityScenarioRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.*
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class PeerTransportTest {
    @get:Rule val foreground = ActivityScenarioRule(ComponentActivity::class.java)

    @SuppressLint("SetJavaScriptEnabled", "JavascriptInterface")
    @Test fun orderedDataChannelExchange() = runBlocking(Dispatchers.Main) {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val peer = DevicePeer(context, this)
        val sender = WebView(context)
        val offer = CompletableDeferred<String>()
        val received = CompletableDeferred<String>()
        try {
            sender.settings.javaScriptEnabled = true
            sender.addJavascriptInterface(object {
                @JavascriptInterface fun description(value: String) { offer.complete(value) }
                @JavascriptInterface fun receive(value: String) { received.complete(value) }
            }, "fixture")
            sender.loadDataWithBaseURL("https://sender.invalid/", """
                <script>
                const pc=new RTCPeerConnection(); const pipe=pc.createDataChannel('wandot.v1');
                pipe.onopen=()=>pipe.send('.'+JSON.stringify({type:'message',id:'verified'}));
                pipe.onmessage=e=>fixture.receive(JSON.parse(e.data.slice(1)).id);
                (async()=>{
                  await pc.setLocalDescription(await pc.createOffer());
                  if (pc.iceGatheringState!=='complete') await new Promise(resolve=>{
                    setTimeout(resolve,2000);
                    pc.onicegatheringstatechange=()=>{if(pc.iceGatheringState==='complete')resolve()};
                  });
                  fixture.description(pc.localDescription.sdp);
                })().catch(()=>fixture.description(''));
                </script>
            """.trimIndent(), "text/html", "utf-8", null)
            val sdp = withTimeout(12000) { offer.await() }
            assertTrue(sdp.isNotBlank())
            val answer = requireNotNull(peer.answer(sdp) { input -> packet("ack", "id" to input.field("id")) })
            sender.evaluateJavascript("void pc.setRemoteDescription({type:'answer',sdp:" + JsonPrimitive(answer) + "})", null)
            assertEquals("verified", withTimeout(15000) { received.await() })
            assertTrue(peer.direct.value)
            sender.evaluateJavascript("pipe.close();pc.close()", null)
            withTimeout(5000) { while (peer.direct.value) delay(100) }
        } finally { peer.close(); sender.destroy() }
    }
}
