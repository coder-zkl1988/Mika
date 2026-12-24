package com.wangzan101.mika.enterprise

import com.wangzan101.mika.core.model.*
import com.wangzan101.mika.settings.*
import kotlinx.coroutines.CancellationException
import okhttp3.OkHttpClient

internal val Provider.isHarness: Boolean get() = signIn == HARNESS_SIGN_IN && id.startsWith("$HARNESS_SIGN_IN:")
internal val ProviderConfig.isHarness: Boolean get() = providerId.startsWith("$HARNESS_SIGN_IN:")

internal fun ProviderStore.displayModel(cfg: ProviderConfig): String =
    if (cfg.isHarness) listedOf(cfg)?.displayName?.ifBlank { null } ?: harnessModelLabel(cfg.model) else cfg.model

internal fun ProviderStore.keepHarnessAccount(activeId: String?) = synchronized(this) {
    providers.value.filter { it.isHarness && it.id != activeId }.forEach { removeProvider(it.id) }
}

/** A single account-owned, read-only provider. Custom providers are never matched by URL. */
internal fun ProviderStore.applyHarnessCatalog(
    id: HarnessIdentity, catalog: List<HarnessModel>, routes: EnterpriseRoutes? = null,
) = synchronized(this) {
    keepHarnessAccount(id.providerId)
    val p = Provider(
        id = id.providerId, name = HARNESS_NAME, kind = ProviderConfig.Kind.OpenAiCompat,
        baseUrl = id.origin + HARNESS_ROOT, signIn = HARNESS_SIGN_IN,
        models = catalog.map { it.listed }, verifiedModels = catalog.mapTo(mutableSetOf()) { it.listed.id },
    )
    val old = configs.value.filter { it.providerId == p.id }
    val byModel = old.associateBy { it.model }
    val owned = ModelOptions.merge(p.models.orEmpty(), ModelOptions.baseOf(p)).map { option ->
        val configId = byModel[option.id]?.id ?: "dsh-" + fingerprint("${p.id}\n${option.id}")
        ProviderConfig(configId, p.kind, p.baseUrl, option.id, option.capabilities, p.name, p.id)
    }
    val combined = owned + configs.value.filterNot { it.isHarness }
    val valid = combined.associateBy { it.id }
    val groups = groups.value.mapNotNull { group ->
        group.copy(members = group.members.filter { it.configId in valid }).takeIf { it.members.isNotEmpty() }
    }
    val previous = roles.value
    var selection = previous.keepOnly(valid.keys, groups.map { it.id }.toSet())
    if (selection.main?.let { valid[it] }?.let { it.isHarness && !it.capabilities.toolCalls } == true)
        selection = selection.copy(main = null)
    if (selection.vision is RoleChoice.Model &&
        selection.resolveConfig(ModelRole.Vision)?.let { valid[it] }?.let { it.isHarness && !it.capabilities.vision } == true)
        selection = selection.copy(vision = RoleChoice.Off)
    // On first login use the enterprise default only when the user has no existing main model.
    if (!selection.hasMain) {
        val candidates = routes?.candidates("chat", "model")?.mapNotNull { route -> owned.find { it.model == route.model } } ?: owned
        candidates.firstOrNull { it.capabilities.toolCalls }?.let { selection = selection.copy(main = it.id) }
    }
    if (previous.vision == RoleChoice.Off || previous.enterpriseVisionAuto == true) {
        selection = selection.withEnterpriseVision(combined, routes)
    }
    val updated = listOf(p) + providers.value.filterNot { it.isHarness }
    if (!saveRoleSelection(updated, combined, selection, groups)) throw HarnessFailure(HarnessIssue.Storage)
    repairUnavailableReasoningEfforts()
}

/** Build each call from the signed-in account's live catalog, never an editable endpoint or saved API key. */
internal class HarnessChatModel(
    private val account: HarnessAccount?,
    private val cfg: ProviderConfig,
    private val setup: ClientSetup,
    client: OkHttpClient,
) : StreamingChatModel {
    private val owner = account?.state?.value?.identity?.takeIf { it.providerId == cfg.providerId }
    private val http = client.newBuilder().followRedirects(false).followSslRedirects(false).retryOnConnectionFailure(false).build()
    override val name get() = cfg.model
    override val capabilities get() = cfg.capabilities

    override suspend fun complete(system: String, messages: List<Message>, tools: List<ToolSpec>): ModelReply =
        invoke(system, messages, tools, null)

    override suspend fun completeStreaming(
        system: String, messages: List<Message>, tools: List<ToolSpec>, onText: (String) -> Unit,
    ): ModelReply = invoke(system, messages, tools, onText)

    private suspend fun invoke(
        system: String, messages: List<Message>, tools: List<ToolSpec>, onText: ((String) -> Unit)?,
    ): ModelReply {
        val service = account ?: throw ModelError.SignInExpired(HARNESS_NAME)
        val id = owner ?: throw ModelError.SignInExpired(HARNESS_NAME)
        try {
            if (!service.state.value.catalogReady) service.refreshModels()
            return service.authorized(id) { session ->
                val model = service.model(id, cfg.model) ?: throw ModelError.ModelNotAvailable(cfg.model)
                val listed = model.listed
                if (tools.isNotEmpty() && listed.toolCalls != true) throw ModelError.ToolsUnsupported(cfg.model)
                val base = session.origin + HARNESS_ROOT
                val caps = capabilities.copy(
                    vision = listed.vision == true, toolCalls = listed.toolCalls == true,
                    maxOutputTokens = listOfNotNull(model.maxOutput, setup.maxOutputTokens).minOrNull(),
                    promptCaching = PromptCaching.Implicit,
                )
                val effort = setup.reasoningEffort?.takeIf { it in listed.reasoningEfforts.orEmpty() }
                val headers = setup.headers.filterKeys { it.equals("User-Agent", true) }
                if (listed.endpoint?.protocol == ModelProtocol.Responses) {
                    // The DSH Responses schema expects instructions as a developer input item.
                    val input = if (system.isEmpty()) messages else listOf(
                        Message(Role.System, listOf(Part.Text(system)), Author.Mika),
                    ) + messages
                    ResponsesModel(base, BearerToken.fixed(session.access), cfg.model, caps, http,
                        headers = headers, reasoningEffort = effort)
                        .completeStreaming("", input, tools, onText ?: {})
                } else {
                    val adapter = OpenAiCompatModel(
                        base, session.access, cfg.model, caps, http, listed.endpoint?.reasoningField,
                        headers, effort, allowParallelField = false,
                    )
                    if (onText != null && model.streaming) adapter.completeStreaming(system, messages, tools, onText)
                    else adapter.complete(system, messages, tools)
                }
            }
        } catch (e: HarnessFailure) {
            throw when (e.issue) {
                HarnessIssue.Expired, HarnessIssue.Denied -> ModelError.SignInExpired(HARNESS_NAME)
                HarnessIssue.Offline -> ModelError.Network()
                else -> ModelError.Server(e.status.takeIf { it > 0 } ?: 503)
            }
        } catch (e: CancellationException) {
            if (service.state.value.identity != id) throw ModelError.SignInExpired(HARNESS_NAME)
            throw e
        }
    }
}

/** Automatic choices are evaluated only inside the active enterprise provider. */
internal fun RoleChoices.withEnterpriseVision(
    configs: List<ProviderConfig>, routes: EnterpriseRoutes? = null,
): RoleChoices {
    if (enterpriseVisionAuto == false || vision is RoleChoice.Group ||
        (enterpriseVisionAuto == null && (vision != RoleChoice.Off || visionFallbacks.isNotEmpty()))) return this
    val selected = configs.firstOrNull { it.id == main && it.isHarness }
        ?: return if (enterpriseVisionAuto == true) copy(vision = RoleChoice.Off) else this
    val available = configs.filter { it.providerId == selected.providerId && it.capabilities.vision }
    val choices = routes?.candidates("vision", "model")?.mapNotNull { route -> available.find { it.model == route.model } } ?: available
    val visionId = resolveConfig(ModelRole.Vision)
    val next = when {
        choices.any { it.id == selected.id } -> RoleChoice.SameAsMain
        else -> (choices.firstOrNull { it.id == visionId } ?: choices.firstOrNull())?.let { RoleChoice.Model(it.id) } ?: RoleChoice.Off
    }
    return copy(vision = next, enterpriseVisionAuto = true)
}
