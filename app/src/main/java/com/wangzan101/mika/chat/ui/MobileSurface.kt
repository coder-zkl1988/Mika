package com.wangzan101.mika.chat.ui

import com.wangzan101.mika.core.model.takeWhole
import kotlinx.serialization.json.*

/** A2UI v1 mobile catalog. Only literal values are interpreted. No executable actions or file locations. */
internal data class MobileSurface(val prose: String, val cards: List<MobileCard>) {
    val plain: String get() = (listOf(prose) + cards.map { it.plain }).filter(String::isNotBlank).joinToString("\n\n")
    val delivery get() = cards.firstOrNull { it.component == "Delivery" }
}

internal data class MobileCard(
    val id: String, val component: String, val title: String, val summary: String,
    val labels: List<String> = emptyList(), val multiple: Boolean = false, val completed: Int = 0,
    val values: List<Double> = emptyList(), val unit: String = "",
) {
    val decision get() = component == "Choice" || component == "Confirmation"
    fun reply(indices: Set<Int>) = title + "\n" + labels.indices.filter { it in indices }.joinToString("\n") { "✓ " + labels[it] }
    fun selected(next: String?): Set<Int> {
        if (!decision || next == null) return emptySet()
        val lines = next.lines().drop(1)
        val indices = labels.indices.filter { "✓ " + labels[it] in lines }.toSet()
        return if ((multiple || indices.size == 1) && reply(indices) == next) indices else emptySet()
    }
    fun value(i: Int): String {
        val value = values[i]
        return (if (value != 0.0 && kotlin.math.abs(value) < 1e-6) value.toString()
            else java.math.BigDecimal.valueOf(value).stripTrailingZeros().toPlainString()) + unit
    }
    val plain get() = (listOf(title, summary) + (if (component == "Weather") listOf(value(0), value(1) + " – " + value(2)) else emptyList()) + labels.mapIndexed { i, label -> when (component) {
        "Progress" -> (if (i < completed) "✓ " else "○ ") + label
        "Data" -> label + "  " + value(i)
        else -> "• " + label
    } }).filter(String::isNotBlank).joinToString("\n")
}

internal object MobileCards {
    private const val MARK = "```a2ui\n"
    private val identifier = Regex("[a-zA-Z0-9_-]{1,64}")
    private fun JsonElement.literal(max: Int = 100): String {
        val p = jsonPrimitive
        require(p.isString && p.content.isNotBlank() && p.content.length <= max && p.content.none { it.isISOControl() || it in '\u202a'..'\u202e' })
        return p.content.trim()
    }
    private fun JsonObject.text(key: String, max: Int = 100) = getValue(key).literal(max)
    private fun JsonObject.id(key: String) = text(key, 64).also { require(identifier.matches(it)) }
    private fun JsonObject.only(vararg keys: String) = require(this.keys.all { it in keys })
    private fun JsonObject.event(key: String): JsonObject {
        only("version", key)
        require(text("version") == "1.0")
        return getValue(key).jsonObject
    }
    private fun decode(o: JsonObject): MobileCard {
        val kind = o.text("component")
        val card = MobileCard(o.id("id"), kind, o.text("title"), o["summary"]?.literal(320).orEmpty())
        fun fields(vararg extra: String) = o.only("id", "component", "title", "summary", *extra)
        return when (kind) {
            "Choice" -> {
                fields("options", "multiple")
                val options = o.getValue("options").jsonArray.map { it.literal() }
                require(options.size in 2..8 && options.distinct().size == options.size)
                val multi = o["multiple"]?.jsonPrimitive?.let { require(!it.isString); it.boolean } ?: false
                card.copy(labels = options, multiple = multi)
            }
            "Confirmation" -> { fields(); card.copy(labels = listOf("取消", "确认")) }
            "Weather" -> {
                fields("temperature", "low", "high", "unit")
                val unit = o.text("unit", 3)
                require(unit == "°C" || unit == "°F")
                val values = listOf("temperature", "low", "high").map { name ->
                    val v = o.getValue(name).jsonPrimitive
                    require(!v.isString && v.double in -200.0..200.0)
                    v.double
                }
                require(values[1] <= values[2])
                card.copy(values = values, unit = unit)
            }
            "Progress" -> {
                fields("steps", "completed")
                val steps = o.getValue("steps").jsonArray.map { it.literal() }
                val count = o.getValue("completed").jsonPrimitive
                require(steps.size in 1..10 && !count.isString && count.int in 0..steps.size)
                card.copy(labels = steps, completed = count.int)
            }
            "Data" -> {
                fields("rows", "unit")
                val rows = o.getValue("rows").jsonArray.map { it.jsonObject.apply { only("label", "value") } }
                require(rows.size in 1..10)
                val values = rows.map {
                    val v = it.getValue("value").jsonPrimitive
                    require(!v.isString && v.double.isFinite() && kotlin.math.abs(v.double) <= 1e15)
                    v.double
                }
                card.copy(labels = rows.map { it.text("label") }, values = values, unit = o["unit"]?.literal(16).orEmpty())
            }
            "Delivery" -> { fields(); card }
            else -> error("Unknown component")
        }
    }
    // During streaming only consume fully closed, top-level events. Incomplete actions stay inert.
    private fun parse(payload: String, partial: Boolean): List<MobileCard> {
        require(payload.length <= 32768)
        var lastEvent = -1
        var depth = 0
        var quoted = false
        var escape = false
        for ((index, ch) in payload.withIndex()) {
            if (escape) { escape = false; continue }
            if (quoted && ch == '\\') { escape = true; continue }
            if (ch == '"') quoted = !quoted
            if (!quoted) when (ch) {
                '[', '{' -> require(++depth <= 12)
                ']', '}' -> {
                    require(--depth >= 0)
                    if (ch == '}' && depth == 1) lastEvent = index
                }
            }
        }
        val json = if (partial) payload.takeWhole(lastEvent + 1) + "]" else payload
        val events = Json.parseToJsonElement(json).jsonArray
        require(events.size in 2..12)
        val create = events[0].jsonObject.event("createSurface")
        val update = events[1].jsonObject.event("updateComponents")
        create.only("surfaceId", "catalogId")
        update.only("surfaceId", "components")
        require(create.text("catalogId") == "urn:iyoung:cards:1" && create.id("surfaceId") == update.id("surfaceId"))
        val nodes = update.getValue("components").jsonArray.map { it.jsonObject }
        require(nodes.size in 1..6 && nodes.first().id("id") == "root")
        val cards = if (nodes.size == 1) listOf(decode(nodes.first())) else {
            val root = nodes.first()
            root.only("id", "component", "children")
            require(root.text("component") == "Column")
            val items = nodes.drop(1).map(::decode)
            require(root.getValue("children").jsonArray.map { it.literal() } == items.map { it.id })
            items
        }
        require(nodes.distinctBy { it.id("id") }.size == nodes.size)
        require(cards.count { it.decision } <= 1 && cards.count { it.component == "Delivery" } <= 1)
        val result = cards.toMutableList()
        for (event in events.drop(2)) {
            val patch = event.jsonObject.event("updateDataModel")
            patch.only("surfaceId", "path", "value")
            require(patch.id("surfaceId") == create.id("surfaceId"))
            val path = patch.text("path")
            val i = result.indexOfFirst { it.component == "Progress" && path == "/${it.id}/completed" }
            require(i >= 0)
            val count = patch.getValue("value").jsonPrimitive
            require(!count.isString && count.int in result[i].completed..result[i].labels.size)
            result[i] = result[i].copy(completed = count.int)
        }
        return result
    }
    fun read(raw: String, streaming: Boolean = false): MobileSurface {
        if (!raw.contains("```a2ui")) return MobileSurface(raw, emptyList())
        val text = raw.replace("\r\n", "\n").trim()
        if (streaming && (text == "```a2ui" || text.endsWith("\n```a2ui"))) {
            return MobileSurface(text.dropLast(7).trimEnd(), emptyList())
        }
        val start = text.indexOf(MARK)
        if (start < 0 || (start > 0 && text[start-1] != '\n') || text.indexOf("```") != start) return MobileSurface(raw, emptyList())
        val prose = text.takeWhole(start).trimEnd()
        val partial = !text.endsWith("\n```")
        if (partial && !streaming) return MobileSurface(raw, emptyList())
        val fallback = MobileSurface(if (streaming) prose else raw, emptyList())
        val payload = text.substring(start + MARK.length).let { if (partial) it else it.dropLast(4) }
        if (partial && !payload.contains("Progress")) return fallback
        return try {
            val cards = parse(payload, partial)
            MobileSurface(prose, if (partial) cards.filter { it.component == "Progress" } else cards)
        } catch (_: Exception) { fallback }
    }

    const val INSTRUCTIONS = """
Use normal Markdown for ordinary answers. Answer the question first, then add only relevant detail. Keep paragraphs short, highlight key phrases sparingly, and use concise two-column tables for comparisons when helpful. Keep material qualifications, units and dates visible. Use Markdown links only for actual sources you consulted. Never invent citations, action buttons, activity logs or timing. Do not add generic follow-up suggestions. For a concrete checklist use Markdown task items. Prefer a short choice or confirmation when a decision is needed and reuse known context. Respect explicit output formats. For decisions, real progress, numeric comparisons or actual attached deliverables you may end a brief answer with ONE fenced a2ui block. Use literal text in the user's language. Example:
```a2ui
[{"version":"1.0","createSurface":{"surfaceId":"plan","catalogId":"urn:iyoung:cards:1"}},{"version":"1.0","updateComponents":{"surfaceId":"plan","components":[{"id":"root","component":"Choice","title":"When?","options":["Morning","Afternoon"]}]}}]
```
Use a short ASCII surfaceId. Each card has title and optional summary. Choice has 2-8 unique text options, optional multiple:true. For meetings, put known participants and agenda in the summary and offer concrete date/time choices before asking for confirmation. Compare alternatives in Markdown tables. For verified weather only, Weather has location and date in title, conditions in summary, numeric temperature, low and high, and unit "°C" or "°F". Never guess weather or measurements. Confirmation has no other fields (native confirm/cancel replies only, never a permission grant). Progress has steps (1-10 strings) and completed (integer count of finished steps). Data has rows (1-10 objects with label and numeric value) and optional unit. Delivery uses only real files attached to this reply, no paths or links. For multiple cards use root Column with children listing card ids in order followed by those cards in components. At most one decision per reply. Never put code, links or tools in cards. Only report known facts. Never invent progress or files. For real progress updates append up to 10 events inside the same array: {"version":"1.0","updateDataModel":{"surfaceId":"plan","path":"/root/completed","value":2}}. Use the Progress card id in the path. Counts never decrease. Do not use cards when exact output is requested.
"""
}
