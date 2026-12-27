package com.example

import com.example.data.local.LocalDatabaseEncryption
import java.io.File
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LocalDatabaseEncryptionTest {
  @Test
  fun `plaintext sqlite header is detected`() {
    val file = File.createTempFile("plain", ".db")
    try {
      file.writeBytes("SQLite format 3\u0000".toByteArray(Charsets.US_ASCII) + ByteArray(100))
      assertTrue(LocalDatabaseEncryption.isPlaintextSqliteFile(file))
    } finally {
      file.delete()
    }
  }

  @Test
  fun `encrypted-looking bytes are not treated as plaintext`() {
    val file = File.createTempFile("encrypted", ".db")
    try {
      file.writeBytes(ByteArray(128) { (it * 37 + 11).toByte() })
      assertFalse(LocalDatabaseEncryption.isPlaintextSqliteFile(file))
    } finally {
      file.delete()
    }
  }

  @Test
  fun `missing or truncated files are not treated as plaintext sqlite`() {
    val file = File.createTempFile("short", ".db")
    try {
      file.writeBytes(byteArrayOf(1, 2, 3))
      assertFalse(LocalDatabaseEncryption.isPlaintextSqliteFile(file))
    } finally {
      file.delete()
    }
    assertFalse(LocalDatabaseEncryption.isPlaintextSqliteFile(File(file.parentFile, "missing.db")))
  }
}
