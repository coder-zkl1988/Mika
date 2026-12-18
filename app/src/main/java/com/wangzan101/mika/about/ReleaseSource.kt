package com.wangzan101.mika.about

import com.wangzan101.mika.BuildConfig

/** Distribution is opt-in at build time. No repository means no probes, cache reads or offers. */
internal object ReleaseSource {
    private val repository = BuildConfig.HIYOUNG_RELEASE_REPOSITORY.takeIf { it.isNotBlank() }
    val page = repository?.let { "https://github.com/$it/releases" }
    val api = repository?.let { "https://api.github.com/repos/$it/releases/latest" }
    val cacheFile = "hiyoung-updates-${repository?.replace('/', '+') ?: "disabled"}.json"
}
