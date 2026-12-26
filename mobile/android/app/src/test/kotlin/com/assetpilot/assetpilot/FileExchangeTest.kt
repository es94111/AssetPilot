package com.assetpilot.assetpilot

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.io.InputStream

class FileExchangeTest {
    @get:Rule
    val folder = TemporaryFolder()

    private val bytes = ByteArray(700_000) { (it % 251).toByte() }

    @Test
    fun `內容完整複製`() {
        val file = File(folder.root, "picked")
        FileExchange.fill(file) { bytes.inputStream() }
        assertArrayEquals(bytes, file.readBytes())
        val out = ByteArrayOutputStream()
        FileExchange.send(file) { out }
        assertArrayEquals(bytes, out.toByteArray())
    }

    @Test
    fun `讀到一半失敗不留下半個檔案`() {
        val file = File(folder.root, "picked")
        val broken = object : InputStream() {
            private var left = 300_000
            override fun read(): Int = if (left-- > 0) 1 else throw IOException("斷線")
        }
        assertThrows(IOException::class.java) { FileExchange.fill(file) { broken } }
        assertFalse(file.exists())
        assertThrows(FileNotFoundException::class.java) { FileExchange.fill(file) { null } }
        assertFalse(file.exists())
    }

    @Test
    fun `關閉時才發現寫不進去也算失敗`() {
        val file = folder.newFile().apply { writeBytes(bytes) }
        val full = object : ByteArrayOutputStream() {
            override fun close() = throw IOException("空間不夠")
        }
        assertThrows(IOException::class.java) { FileExchange.send(file) { full } }
        assertThrows(FileNotFoundException::class.java) { FileExchange.send(file) { null } }
    }
}
