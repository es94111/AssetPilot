package com.assetpilot.assetpilot

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream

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
    fun `存不成時只刪掉寫到一半和空的檔案`() {
        val file = folder.newFile().apply { writeBytes(bytes) }
        val full = object : ByteArrayOutputStream() {
            override fun write(b: ByteArray, off: Int, len: Int) = throw IOException("空間不夠")
        }
        fun dropped(empty: Boolean, open: () -> OutputStream?): Boolean {
            var dropped = false
            assertThrows(IOException::class.java) { FileExchange.place(file, open, { empty }, { dropped = true }) }
            return dropped
        }
        assertFalse("打不開時，原本的備份還是完整的", dropped(empty = false) { throw FileNotFoundException() })
        assertFalse(dropped(empty = false) { null })
        assertTrue("系統剛建立的空檔案", dropped(empty = true) { throw FileNotFoundException() })
        assertTrue("已經清空、寫到一半", dropped(empty = false) { full })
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
