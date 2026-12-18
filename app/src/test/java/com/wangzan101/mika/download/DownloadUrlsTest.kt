package com.wangzan101.mika.download

import com.wangzan101.mika.about.UpdateMirror
import com.wangzan101.mika.voice.ondevice.VoicePackCatalog
import org.junit.Assert.fail
import org.junit.Test
import java.io.File

class DownloadUrlsTest {
    private val page = "https://github.com/example-org/mobile/releases"
    private val voice = "https://github.com/example-org/models/releases/download/voice-models-v1/"
    private val mirrors = listOf(UpdateMirror("m", "GhFast", "https://ghfast.top/"))
    private val release = "https://github.com/example-org/models/releases/download/voice-models-v1/sensevoice-small-int8--tokens.txt"
    private val upstream = "https://huggingface.co/csukuangfj/sherpa-onnx-whisper-base/resolve/bb53ee204431c90d314c1cc08d28d23e5b7927cc/base-tokens.txt"

    /** 和更新原来的规则一模一样:官方附件,或「镜像前缀 + 官方地址」,都得是 .apk。 */
    @Test fun apkRulesUnchanged() {
        val official = "https://github.com/example-org/mobile/releases/download/v0.2.0/iYoung.apk"
        DownloadUrls.requireTrusted(official, official, mirrors, ".apk", page)
        DownloadUrls.requireTrusted("https://ghfast.top/$official", official, mirrors, ".apk", page)
        DownloadUrls.requireTrusted(official.replace(".apk", ".APK"), official.replace(".apk", ".APK"), mirrors, ".apk", page)
        for ((url, allowed) in listOf(
            "https://ghfast.top/$official" to emptyList(),
            "http://ghfast.top/$official" to mirrors,
            "https://evil.test/$official" to mirrors,
            "https://ghfast.top/$official?x=1" to mirrors,
            "https://user:pass@ghfast.top/$official" to mirrors,
            "https://ghfast.top/https://github.com/example-org/mobile/releases/download/v0.2.0/other.apk" to mirrors,
            "https://ghfast.top/https://github.com/example-org/mobile/releases/tag/v0.2.0" to mirrors,
        )) rejects { DownloadUrls.requireTrusted(url, official, allowed, ".apk", page) }
        for (url in listOf(
            "http://github.com/example-org/mobile/releases/download/v0.2.0/iYoung.apk",
            "https://github.com.evil.test/example-org/mobile/releases/download/v0.2.0/iYoung.apk",
            "https://github.com/other/iYoung/releases/download/v0.2.0/iYoung.apk",
            "https://github.com/example-org/mobile/releases/download/%2e%2e/%2E%2e/%2e%2e/%2e%2e/other/x.apk",
            "https://github.com/example-org/mobile/releases/download/v0.2.0/iYoung.zip",
            "https://user:pass@github.com/example-org/mobile/releases/download/v0.2.0/iYoung.apk",
            "https://github.com:8443/example-org/mobile/releases/download/v0.2.0/iYoung.apk",
            // 语音包的上游主机不能拿来当更新包的官方地址。
            "https://github.com/example-org/models/releases/download/v0.2.0/iYoung.apk",
            "https://huggingface.co/x/y/resolve/bb53ee204431c90d314c1cc08d28d23e5b7927cc/iYoung.apk",
        )) rejects { DownloadUrls.requireTrusted(url, url, mirrors, ".apk", page) }
    }

    @Test fun packAcceptsReleaseAndMirrorPrefix() {
        DownloadUrls.requireTrusted(release, release, mirrors, null, voice)
        DownloadUrls.requireTrusted("https://ghfast.top/$release", release, mirrors, null, voice)
        DownloadUrls.requireTrusted(upstream, upstream, mirrors, null, voice)
    }

    @Test fun noRepositoryRejectsAllReleaseDownloads() {
        val apk = "$page/download/v1/mobile.apk"
        rejects { DownloadUrls.requireTrusted(apk, apk, mirrors, ".apk", null) }
        rejects { DownloadUrls.requireTrusted(release, release, mirrors, null, null) }
        rejects { DownloadUrls.requireTrusted("https://ghfast.top/$release", release, mirrors, null, null) }
    }

    @Test fun packAcceptsEveryBundledCatalogUrl() {
        val catalog = VoicePackCatalog.parse(File("src/main/assets/voice-models/catalog.json").readText()) { _, _ -> true }
        for (entry in catalog.packs) for (f in entry.files) {
            org.junit.Assert.assertNull(catalog.releaseUrl(entry, f))
            val u = catalog.upstreamUrl(entry, f)
            DownloadUrls.requireTrusted(u, u, mirrors, null)
        }
    }

    @Test fun packRejectsOtherHostsAndUserinfo() {
        for (url in listOf(
            "https://evil.test/csukuangfj/sherpa-onnx-whisper-base/resolve/bb53ee204431c90d314c1cc08d28d23e5b7927cc/base-tokens.txt",
            "http://huggingface.co/csukuangfj/sherpa-onnx-whisper-base/resolve/bb53ee204431c90d314c1cc08d28d23e5b7927cc/base-tokens.txt",
            "https://user@huggingface.co/csukuangfj/sherpa-onnx-whisper-base/resolve/bb53ee204431c90d314c1cc08d28d23e5b7927cc/base-tokens.txt",
            "https://user:pass@github.com/example-org/models/releases/download/voice-models-v1/x",
            "https://huggingface.co:8443/csukuangfj/sherpa-onnx-whisper-base/resolve/bb53ee204431c90d314c1cc08d28d23e5b7927cc/base-tokens.txt",
            "https://huggingface.co.evil.test/csukuangfj/sherpa-onnx-whisper-base/resolve/bb53ee204431c90d314c1cc08d28d23e5b7927cc/base-tokens.txt",
            // 上游只认固定提交,不认会变的分支。
            "https://huggingface.co/csukuangfj/sherpa-onnx-whisper-base/resolve/main/base-tokens.txt",
            "https://github.com/other/iYoung/releases/download/voice-models-v1/x",
            "https://raw.githubusercontent.com/openai/whisper/main/LICENSE",
        )) rejects { DownloadUrls.requireTrusted(url, url, mirrors, null, voice) }
        for ((url, official, allowed) in listOf(
            Triple("https://ghfast.top/$release", release, emptyList()),
            Triple("https://evil.test/$release", release, mirrors),
            Triple("https://user@ghfast.top/$release", release, mirrors),
            Triple("https://ghfast.top/$release?x=1", release, mirrors),
            Triple(release, upstream, mirrors),
            // 镜像只镜像 GitHub 发布附件,不拿来转 HuggingFace。
            Triple("https://ghfast.top/$upstream", upstream, mirrors),
        )) rejects { DownloadUrls.requireTrusted(url, official, allowed, null, voice) }
    }

    private fun rejects(block: () -> Unit) {
        try {
            block()
            fail("expected rejection")
        } catch (_: IllegalArgumentException) {
        }
    }
}
