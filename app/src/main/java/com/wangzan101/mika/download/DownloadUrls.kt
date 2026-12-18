package com.wangzan101.mika.download

import com.wangzan101.mika.about.ReleaseSource
import com.wangzan101.mika.about.UpdateMirror
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl

/**
 * 下载地址的白名单,App 更新和语音包共用。地址只能是「官方地址」本身,或「内置/用户添加的镜像前缀 + 官方地址」。
 * 镜像本身仍由用户信任;下载完照样校验大小、摘要(更新包还验签名),地址放宽不会让别的文件装进来。
 *
 * - 更新包([suffix] 为 `.apk`):官方地址只能是 iYoung 仓库的 HTTPS 发布附件。
 * - 语音包([suffix] 为空):官方地址是清单给出的 Release 地址或上游地址,调用方传入这个文件的精确地址。
 *   上游地址只认 HuggingFace 固定提交(`/resolve/<提交>/`),
 *   以及清单里单独写明、同样固定提交的 GitHub 原始文件(许可证原文)。镜像只镜像 GitHub 发布附件。
 */
object DownloadUrls {
    private val commit = "[0-9a-f]{40}"
    /** 上游主机和它的固定提交路径形式:`/<作者>/<仓库>/resolve/<提交>/…`、`/<作者>/<仓库>/<提交>/…`。 */
    private val upstream = mapOf(
        "huggingface.co" to Regex("/[^/]+/[^/]+/resolve/$commit/.+"),
        "raw.githubusercontent.com" to Regex("/[^/]+/[^/]+/$commit/.+"),
    )

    /** Only artifacts from an explicitly configured distribution are eligible. */
    fun requireRelease(url: String, suffix: String?, base: String?) {
        val root = requireNotNull(base) { "distribution not configured" }.toHttpUrl()
        val parsed = url.toHttpUrl()
        requireHttps(root)
        requireHttps(parsed)
        require(root.host == "github.com" && parsed.host == root.host)
        val path = if (suffix == null) root.encodedPath else "${root.encodedPath}/download/"
        require(path.matches(Regex("/[^/]+/[^/]+/releases/download/(?:[^/]+/)?")))
        require(parsed.encodedPath.startsWith(path))
        requireSuffix(parsed, suffix)
    }

    /** Check the original address before accepting any exact mirror prefix. Voice mirrors
     * may only proxy a configured release, never an upstream model or license. */
    fun requireTrusted(
        url: String, official: String, mirrors: List<UpdateMirror>, suffix: String?,
        base: String? = if (suffix == null) null else ReleaseSource.page,
    ) {
        val upstreamFile = suffix == null && official.toHttpUrl().host in upstream
        if (upstreamFile) {
            require(url == official)
            val parsed = official.toHttpUrl()
            requireHttps(parsed)
            require(parsed.query == null && parsed.fragment == null)
            require(upstream.getValue(parsed.host).matches(parsed.encodedPath))
            return
        }
        requireRelease(official, suffix, base)
        if (url == official) return
        require(mirrors.any { url == it.prefix + official }) { "not an official or configured mirror URL" }
        val parsed = url.toHttpUrl()
        require(parsed.isHttps)
        require(parsed.username.isEmpty() && parsed.password.isEmpty())
        requireSuffix(parsed, suffix)
    }

    private fun requireHttps(parsed: HttpUrl) {
        require(parsed.isHttps && parsed.port == 443)
        require(parsed.username.isEmpty() && parsed.password.isEmpty())
    }

    private fun requireSuffix(parsed: HttpUrl, suffix: String?) {
        if (suffix != null) require(parsed.encodedPath.endsWith(suffix, ignoreCase = true))
    }
}
