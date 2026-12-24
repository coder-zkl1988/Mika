package com.wangzan101.mika.enterprise

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.*
import org.junit.Test

class EnterpriseRoutesTest {
    @Test fun onlyNegotiatedRoutesOfTheCorrectKindAreActive() {
        val payload = """{"version":1,"revision":"17","routes":[
            {"role":"vision","routeId":"b","kind":"model","priority":2,"enabled":true},
            {"role":"vision","routeId":"a","kind":"model","enabled":true,"priority":1},
            {"role":"vision","routeId":"no","kind":"model","enabled":"true"},
            {"role":"vision","routeId":"job","kind":"job","enabled":true},
            {"role":"asr","routeId":"asr","kind":"tool","enabled":false}]}"""
        val catalog = EnterpriseRoutes.parse(Json.parseToJsonElement(payload).jsonObject)!!
        assertEquals(listOf("a", "b"), catalog.candidates("vision", "model").map { it.id })
        assertTrue(catalog.candidates("asr", "tool").isEmpty())
        assertNull(EnterpriseRoutes.parse(Json.parseToJsonElement(payload.replaceFirst("1", "2")).jsonObject))
    }
}
