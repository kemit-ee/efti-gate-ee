import edelivery.PartyId
import klite.Config
import bodyOrThrowStatusOnly
import klite.http.get
import klite.http.post
import klite.plus
import java.net.URI
import java.net.http.HttpClient
import java.util.*

/* Dev implementation of ruuter client. allows making queries to mock edelivery platform */
class RuuterClientDev(
  http: HttpClient,
  baseUrl: URI = URI(Config["RUUTER_URL"]),
  internalServiceToken: String = Config["INTERNAL_SERVICE_TOKEN"],
  /** The mock platform's API key, from the environment (never in the jar); empty sends none and the mock denies. */
  private val mockPlatformApiKey: String = Config.optional("MOCK_PLATFORM_API_KEY", ""),
): RuuterClient(http, baseUrl, internalServiceToken) {
  override fun getDataset(xml: String, requestId: UUID, receiverId: PartyId): String {
    if (receiverId.value == "mock-edelivery") {
      return http.get(baseUrl + "/mock-platform/v1/dataset-edelivery") {
        header("Content-Type", "text/xml")
        if (mockPlatformApiKey.isNotEmpty()) header("x-api-key", mockPlatformApiKey)
        header("x-request-id", requestId.toString())
      }.bodyOrThrowStatusOnly()
    }

    return super.getDataset(xml, requestId, receiverId)
  }

  override fun followUp(xml: String, requestId: UUID, receiverId: PartyId): String? {
    if (receiverId.value == "mock-edelivery") {
      return http.post(baseUrl + "/mock-platform/v1/dataset-edelivery/${requestId}/follow-up", xml) {
        header("Content-Type", "text/xml")
        if (mockPlatformApiKey.isNotEmpty()) header("x-api-key", mockPlatformApiKey)
        header("x-request-id", requestId.toString())
      }.bodyOrThrowStatusOnly()
    }
    return super.followUp(xml, requestId, receiverId)
  }
}
