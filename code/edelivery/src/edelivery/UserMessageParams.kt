package edelivery

data class UserMessageParams(
  val requestKey: RequestKey,
  val action: String = "eftiGateAction",
  val service: String = "bdx:noprocess",
  val serviceType: String? = "tc1",
  /** The peer's `ConversationId` when answering a peer-initiated conversation; null means [RequestKey.requestId] (our own UUID). */
  val conversationId: String? = null,
)
