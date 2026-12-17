package edelivery.tools

import edelivery.EDeliveryMessageGenerator
import edelivery.KeyManager
import edelivery.RequestKey
import edelivery.UserMessageParams
import edelivery.soap
import edelivery.PartyId
import edelivery.PartyRegistry
import edelivery.Party
import edelivery.EDeliveryParty
import java.io.ByteArrayOutputStream
import java.io.File
import java.net.URI
import java.util.UUID

/**
 * Manual tool: builds a signed and encrypted AS4 request (message.bin) the way a peer gate would, with the keystore
 * of the sender. Run with `./gradlew edelivery:as4Message` (see the README block in docs/test-cases/as4-msh.md).
 *
 * Environment:
 *   OWN_GATE_ID         the sender's gate id (also the keystore alias; falls back to "poc")
 *   KEYSTORE_DIR        directory holding own.p12
 *   KEYSTORE_PASSWORD   password of own.p12
 *   RECEIVER_ID         the receiving gate id, e.g. EU-EE
 *   RECEIVER_CERT_FILE  PEM of the receiver's eDelivery certificate (the one in that environment's registry)
 *   PAYLOAD_FILE        the FTI019/FTI009/FTI025 XML to send
 *   OUT_FILE            where to write the multipart body (default message.bin)
 */
fun main() {
  fun env(name: String) = System.getenv(name)?.takeIf { it.isNotBlank() } ?: error("$name is required")
  val receiverId = PartyId(env("RECEIVER_ID"))
  val receiver = EDeliveryParty(receiverId, URI("https://receiver.invalid/services/msh"), File(env("RECEIVER_CERT_FILE")).readText())
  val registry = object : PartyRegistry {
    override fun get(id: PartyId): Party = if (id == receiverId) receiver else error("unknown party $id")
    override fun onChange(listener: (Party) -> Unit) {}
    override fun list() = listOf<Party>(receiver)
  }
  val generator = EDeliveryMessageGenerator(KeyManager(registry))
  val payload = File(env("PAYLOAD_FILE")).readText()
  val (soapXml, attachment) = generator.requestMessage(UserMessageParams(RequestKey(receiverId, UUID.randomUUID())), payload)

  val boundary = "----=_Part_${UUID.randomUUID()}"
  val body = ByteArrayOutputStream().apply {
    write("--$boundary\r\nContent-Type: $soap\r\nContent-Transfer-Encoding: binary\r\n\r\n".toByteArray())
    write(soapXml.toByteArray())
    write("\r\n--$boundary\r\nContent-Type: application/octet-stream\r\nContent-Transfer-Encoding: binary\r\nContent-Description: Attachment\r\nContent-ID: <message>\r\n\r\n".toByteArray())
    write(attachment)
    write("\r\n--$boundary--".toByteArray())
  }.toByteArray()
  val out = File(System.getenv("OUT_FILE") ?: "message.bin")
  out.writeBytes(body)
  println("wrote ${out.absolutePath} (${body.size} bytes)")
  println("""Content-Type: multipart/related; type="$soap"; boundary="$boundary"""")
}
