package com.wangzan101.mika.enterprise

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject

internal data class EnterpriseRoute(
    val role: String,
    val id: String,
    val kind: String,
    val model: String?,
    val priority: Long,
    val enabled: Boolean,
    val reason: String?,
)

internal data class EnterpriseRoutes(val revision: String, val routes: List<EnterpriseRoute>) {
    fun candidates(role: String, kind: String) = routes.filter { it.role == role && it.kind == kind && it.enabled }
        .sortedWith(compareBy(EnterpriseRoute::priority, EnterpriseRoute::id))

    companion object {
        fun parse(value: JsonObject): EnterpriseRoutes? {
            if (value.number("version") != 1L) return null
            val revision = value.string("revision")?.takeIf { it.isNotBlank() } ?: return null
            val items = value["routes"] as? JsonArray ?: return null
            return EnterpriseRoutes(revision, items.mapNotNull { item ->
                val row = item as? JsonObject ?: return@mapNotNull null
                val id = row.string("routeId")?.takeIf { it.isNotBlank() && it.length <= 128 } ?: return@mapNotNull null
                EnterpriseRoute(row.string("role") ?: return@mapNotNull null, id,
                    row.string("kind") ?: return@mapNotNull null, row.string("modelRef"),
                    row.number("priority") ?: Long.MAX_VALUE, row.bool("enabled") == true, row.string("reason"))
            })
        }
    }
}

internal data class HarnessCatalogResult(val entries: List<HarnessModel>, val routes: EnterpriseRoutes?)
