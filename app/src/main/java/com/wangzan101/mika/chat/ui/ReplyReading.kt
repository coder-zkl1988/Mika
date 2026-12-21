package com.wangzan101.mika.chat.ui

import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import com.wangzan101.mika.ui.MdBlock
import com.wangzan101.mika.ui.MarkdownModel
import java.net.URI
import java.security.MessageDigest
import java.time.DayOfWeek
import java.time.ZonedDateTime
import java.time.temporal.TemporalAdjusters

internal data class ReplyReading(val links: Map<String, String>, val checks: List<String>) {
    companion object {
        fun from(prose: String): ReplyReading {
            val links = linkedMapOf<String, String>()
            val checks = mutableListOf<String>()
            fun scan(text: AnnotatedString) {
                for (span in text.getLinkAnnotations(0, text.length)) {
                    val url = (span.item as? LinkAnnotation.Url)?.url ?: continue
                    val parsed = runCatching { URI(url) }.getOrNull() ?: continue
                    if (parsed.scheme?.lowercase() !in listOf("https", "http") || parsed.host == null || parsed.userInfo != null) continue
                    links.putIfAbsent(url, text.text.substring(span.start, span.end).trim().ifBlank { parsed.host })
                }
            }
            fun walk(blocks: List<MdBlock>) {
                for (block in blocks) when (block) {
                    is MdBlock.Para -> scan(block.text)
                    is MdBlock.Heading -> scan(block.text)
                    is MdBlock.Quote -> walk(block.blocks)
                    is MdBlock.ListBlock -> block.items.forEach { item ->
                        val first = (item.firstOrNull() as? MdBlock.Para)?.text?.text.orEmpty()
                        if (first.startsWith("[ ] ") || first.startsWith("☐ ")) checks += first.substringAfter("] ", first.removePrefix("☐ ")).trim()
                        walk(item)
                    }
                    is MdBlock.Table -> {
                        block.header.forEach(::scan)
                        block.rows.forEach { row ->
                            row.forEach(::scan)
                            val entry = row.map { it.text.trim() }.filter { it.isNotBlank() }.joinToString(" · ")
                            if (entry.isNotBlank()) checks += entry
                        }
                    }
                    else -> Unit
                }
            }
            walk(MarkdownModel.parse(prose))
            return ReplyReading(links, checks.takeIf { it.size >= 2 }.orEmpty())
        }
    }
}

internal fun reviewDates(now: ZonedDateTime): List<Long> {
    val tomorrow = now.toLocalDate().plusDays(1)
    val monday = tomorrow.with(TemporalAdjusters.next(DayOfWeek.MONDAY))
    return listOf(tomorrow.atTime(9, 0), tomorrow.atTime(18, 0), monday.atTime(9, 0))
        .map { it.atZone(now.zone).toInstant().toEpochMilli() }
}

internal fun Exchange.replyText(): String? = (status as? ExchangeStatus.Done)?.let { (deskReply ?: it.answer).takeIf(String::isNotBlank) }

/** Preferences contain only local flags, not the text of saved messages. */
internal fun Exchange.replyKey(thread: String, index: Int): String {
    val message = runId ?: "$index/${replyText().orEmpty()}"
    val hash = MessageDigest.getInstance("SHA-256").digest("$thread/$message".toByteArray())
    return hash.take(16).joinToString("") { "%02x".format(it) }
}
