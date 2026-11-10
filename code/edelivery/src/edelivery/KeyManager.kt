package edelivery

import klite.*
import java.io.FileInputStream
import java.security.*
import java.security.cert.CertificateException
import java.security.cert.CertificateFactory
import java.security.cert.X509Certificate
import java.util.concurrent.ConcurrentHashMap

class KeyManager (private val partyRegistry: PartyRegistry) {
  private val log = logger()

  private val keyStoreDir = Config.optional("KEYSTORE_DIR", "certs")
  private val keyStorePassword = Config.optional("KEYSTORE_PASSWORD", "changeit").toCharArray()

  private val ownKeys = KeyStore.getInstance("pkcs12").apply {
    // The keystore is always a mounted file, never part of the jar. Unit tests load a test-only keystore from
    // the TEST classpath (test/edelivery/test-own.p12), which is not packaged into the service jar or image.
    val stream = if (Config.isTest) KeyManager::class.java.getResourceAsStream("test-own.p12")
      ?: error("test-own.p12 not on the test classpath")
    else FileInputStream("$keyStoreDir/own.p12")
    stream.use { load(it, keyStorePassword) }
  }

  private val partyCerts = ConcurrentHashMap<PartyId, X509Certificate>()
  private val gateCertSkis = ConcurrentHashMap<X509Certificate, String>()

  val partyId = Config.partyId
  private val ownAlias = partyId.value.takeIf { ownKeys.containsAlias(it) } ?: "poc"
  // Legacy in-process key access: superseded by Turvis in turvis mode (SPEC 7.1), removed by #312. Trust model: docs/architecture/security-and-compliance/perimeter-trust-model.md
  val ownPrivateKey = ownKeys.getKey(ownAlias, keyStorePassword) as PrivateKey
  val ownCert = ownKeys.getCertificate(ownAlias) as X509Certificate
  val ownCertSki = certSki(ownCert)
  val ownCertSerialNumber = ownCert.serialNumber.toString()

  fun acceptsReceiver(partyId: PartyId): Boolean =
    partyId == this.partyId || (!Config.isProd && runCatching { receiverCert(partyId) == ownCert }.getOrDefault(false))

  init {
    log.info("partyId: $partyId, KeyIdentifier/SKI: $ownCertSki, SerialNumber: $ownCertSerialNumber")
    partyRegistry.onChange { gate -> partyCerts.remove(gate.id) }
  }

  fun receiverCert(partyId: PartyId): X509Certificate {
    val cert = partyCerts.getOrPut(partyId) { partyRegistry[partyId].eDeliveryCert.toX509() }
    try {
      cert.checkValidity()
    } catch (e: CertificateException) {
      throw SecurityException("Invalid eDelivery certificate for $partyId: ${e.message}", e)
    }
    return cert
  }

  fun certSki(cert: X509Certificate): String = gateCertSkis.getOrPut(cert) {
    val ext = cert.getExtensionValue("2.5.29.14")
    val skiBytes = ext?.copyOfRange(4, ext.size) ?: sha1(cert.publicKey.bitString())
    skiBytes.base64Encode().also {
      log.info("${cert.subjectX500Principal.name} - KeyIdentifier/SKI: $it (extension: ${ext != null})")
    }
  }
}

private fun sha1(data: ByteArray) = MessageDigest.getInstance("SHA-1").digest(data)

private fun PublicKey.bitString() = encoded.let { it.sliceArray(24 until it.size) } // drop RSA algId
