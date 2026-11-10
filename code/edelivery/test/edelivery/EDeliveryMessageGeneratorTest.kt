package edelivery

import io.mockk.every
import io.mockk.mockk
import klite.xml.XmlParser
import org.junit.jupiter.api.Test
import java.io.File
import java.io.StringReader
import javax.xml.transform.stream.StreamSource
import javax.xml.validation.SchemaFactory

class EDeliveryMessageGeneratorTest {
  val partyId = PartyId("receiver")
  val cert = javaClass.getResourceAsStream("test-cert.pem")!!.reader().use { it.readText() }
  val party = mockk<Party> {
    every { eDeliveryCert } returns cert
  }

  val partyRegistry = mockk<PartyRegistry>(relaxUnitFun = true) {
    every { this@mockk[partyId] } returns party
  }
  val keyManager = KeyManager(partyRegistry)
  val generator = EDeliveryMessageGenerator(keyManager)
  val xmlParser = XmlParser()
  val xsdValidator = SchemaFactory.newInstance("http://www.w3.org/2001/XMLSchema").newSchema(
    listOf("soap.xsd", "ebms-header.xsd").map { StreamSource(File("xsd/$it")) }.toTypedArray()
  ).newValidator()

  @Test fun requestMessage() {
    val req = generator.requestMessage(UserMessageParams(RequestKey(partyId)), "<payload/>")
    validateXsd(req.first)
  }

  @Test fun responseMessage() {
    val req = generator.requestMessage(UserMessageParams(RequestKey(partyId)), "<payload/>")
    val header = xmlParser.parse<MessageHeader>(req.first)
    val res = generator.responseMessage(header)
    validateXsd(res)
  }

  /** S4: a peer's non-UUID ConversationId is answered with its own value, XML-escaped; our MessageId stays requestId@party. */
  @Test fun `the answer echoes the peer's conversation id escaped and keeps our message id`() {
    val key = RequestKey(partyId)
    val xml = generator.unsignedRequestEnvelope(UserMessageParams(key, conversationId = "a<b&c"), "")
    kotlin.test.assertTrue("<eb:ConversationId>a&lt;b&amp;c</eb:ConversationId>" in xml, xml)
    kotlin.test.assertTrue("<eb:MessageId>${generator.messageId(UserMessageParams(key))}</eb:MessageId>" in xml, xml)
    kotlin.test.assertEquals("${key.requestId}@${keyManager.partyId}", generator.messageId(UserMessageParams(key)))
    val own = generator.unsignedRequestEnvelope(UserMessageParams(key), "")
    kotlin.test.assertTrue("<eb:ConversationId>${key.requestId}</eb:ConversationId>" in own, own)
  }

  /** S1: the key must fit the `aes128-gcm` URI the envelope declares, or a conformant peer (Domibus) cannot decrypt. */
  @Test fun `session key is AES-128 as the declared aes128-gcm URI says`() {
    kotlin.test.assertEquals(16, generator.generateAESKey().encoded.size)
    val (xml, _) = generator.requestMessage(UserMessageParams(RequestKey(partyId)), "<payload/>")
    kotlin.test.assertTrue("xmlenc11#aes128-gcm" in xml)
  }

  private fun validateXsd(xml: String) {
    xsdValidator.validate(StreamSource(StringReader(xml)))
  }
}
