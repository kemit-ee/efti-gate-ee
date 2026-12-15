package edelivery.tools

import java.io.File
import java.io.FileInputStream
import java.security.KeyStore
import java.security.PrivateKey
import java.security.spec.MGF1ParameterSpec
import java.util.Base64
import java.util.zip.GZIPInputStream
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.OAEPParameterSpec
import javax.crypto.spec.PSource
import javax.crypto.spec.SecretKeySpec

/**
 * Manual tool: reads an AS4 message addressed to your gate (the raw `multipart/related` body, for example the request a
 * gate posted to your eDeliveryUrl and webhook.site captured) and prints the decrypted payload (for example an FTI021
 * search response). The private key stays local.
 *
 * Environment:
 *   KEYSTORE_DIR       directory holding own.p12
 *   KEYSTORE_PASSWORD  password of own.p12
 *   OWN_GATE_ID        keystore alias (optional; the first key entry is used when absent)
 *   IN_FILE            the raw message body, byte for byte as received
 *   OUT_FILE           optional, also write the payload there
 */
fun main() {
  fun env(name: String) = System.getenv(name)?.takeIf { it.isNotBlank() } ?: error("$name is required")
  val password = env("KEYSTORE_PASSWORD").toCharArray()
  val ks = KeyStore.getInstance("pkcs12").apply { FileInputStream(File(env("KEYSTORE_DIR"), "own.p12")).use { load(it, password) } }
  val alias = System.getenv("OWN_GATE_ID")?.takeIf { ks.containsAlias(it) }
    ?: ks.aliases().toList().first { ks.isKeyEntry(it) }
  val key = ks.getKey(alias, password) as PrivateKey

  // ISO-8859-1 maps every byte to one char, so the binary attachment survives the round trip unchanged
  val raw = String(File(env("IN_FILE")).readBytes(), Charsets.ISO_8859_1)
  val body = raw.trimStart('\r', '\n')
  val delimiter = body.substringBefore("\r\n").takeIf { it.startsWith("--") } ?: body.substringBefore("\n").trimEnd('\r').also { require(it.startsWith("--")) { "no MIME boundary on the first line" } }
  val parts = body.split("\r\n$delimiter").map { it.removePrefix(delimiter).trimStart('\r', '\n') }.filter { it.isNotBlank() && !it.startsWith("--") }
  require(parts.size >= 2) { "expected an envelope part and an attachment part, found ${parts.size}" }
  fun partBody(p: String) = p.substringAfter("\r\n\r\n", p.substringAfter("\n\n"))
  val soapXml = String(partBody(parts[0]).toByteArray(Charsets.ISO_8859_1), Charsets.UTF_8)
  val attachment = partBody(parts[1]).toByteArray(Charsets.ISO_8859_1)

  val encryptedKeyB64 = Regex("<xenc:EncryptedKey.*?<xenc:CipherValue>(.*?)</xenc:CipherValue>", RegexOption.DOT_MATCHES_ALL)
    .find(soapXml)?.groupValues?.get(1)?.replace(Regex("\\s"), "") ?: error("no xenc:EncryptedKey/CipherValue in the envelope")
  val rsa = Cipher.getInstance("RSA/ECB/OAEPWithSHA-256AndMGF1Padding")
  rsa.init(Cipher.DECRYPT_MODE, key, OAEPParameterSpec("SHA-256", "MGF1", MGF1ParameterSpec.SHA256, PSource.PSpecified.DEFAULT))
  val aesKey = SecretKeySpec(rsa.doFinal(Base64.getMimeDecoder().decode(encryptedKeyB64)), "AES")

  val aes = Cipher.getInstance("AES/GCM/NoPadding")
  aes.init(Cipher.DECRYPT_MODE, aesKey, GCMParameterSpec(128, attachment.copyOfRange(0, 12)))
  val plain = aes.doFinal(attachment, 12, attachment.size - 12)
  val xml = if (plain.size > 2 && plain[0] == 0x1f.toByte() && plain[1] == 0x8b.toByte()) GZIPInputStream(plain.inputStream()).readBytes() else plain
  System.getenv("OUT_FILE")?.takeIf { it.isNotBlank() }?.let { File(it).writeBytes(xml); System.err.println("wrote $it (${xml.size} bytes)") }
  println(String(xml, Charsets.UTF_8))
}
