package com.example.architecture

import java.nio.file.{Files, Path, Paths}
import java.util.regex.Pattern
import scala.jdk.CollectionConverters._

/** Every WartRemover suppression is listed, with its ADR, and the list only shrinks.
  *
  * Scala 2.13 exempts one site from a wart with a SuppressWarnings annotation naming "org.wartremover.warts.<Wart>", and
  * nothing reports such an annotation once it is no longer needed. This test closes that gap: it finds every such
  * annotation in the .scala files under the repository root (skipping target, project and hidden folders) and compares
  * them with `ListFile`, one line per annotation that names the wart:
  * {{{
  * src/main/scala/com/acme/interop/JdbcRows.scala: Null  # ADR-0007 the JDBC driver returns null for SQL NULL
  * }}}
  * It fails when a file suppresses a wart more often than the list holds (a new, unlisted suppression), when the list
  * holds a line no suppression matches any more (stale: delete it), and when a line cannot be read or names no ADR.
  *
  * The root is the environment variable WART_REPOSITORY_ROOT, else the nearest folder with a .git above the working
  * directory. Copy this file into the existing test project (munit) and `wart-suppressions.txt` to the root; set the
  * package line.
  */
class WartSuppressionsAreListedTest extends munit.FunSuite {

  /** The list, from the repository root. */
  val ListFile = "wart-suppressions.txt"

  private val Warts = "org" + "\\.wartremover\\.warts\\.(\\w+)"
  private val Annotation = Pattern.compile("@(?:java\\.lang\\.)?SuppressWarnings\\s*\\(\\s*Array\\s*\\(([^)]*)\\)")
  private val Wart = Pattern.compile(Warts)
  private val Entry = Pattern.compile("^(?<path>[^:#\\s]+\\.scala):\\s*(?<wart>\\w+)\\s*#\\s*(?<why>.*)$")
  private val Adr = Pattern.compile("ADR-\\d+")
  private val Skipped = Set("target", "project", "node_modules")

  test("every WartRemover suppression is listed with its ADR, and every listed one still exists") {
    val root = repositoryRoot()
    val list = root.resolve(ListFile)
    val problems = List.newBuilder[String]

    val listed = scala.collection.mutable.Map.empty[(String, String), Int].withDefaultValue(0)
    if (Files.exists(list))
      read(list).split("\n").toList.map(_.trim).zipWithIndex.foreach { case (line, i) =>
        if (line.nonEmpty && !line.startsWith("#")) {
          val m = Entry.matcher(line)
          if (!m.matches()) problems += s"$ListFile:${i + 1}: '$line' is not '<path>.scala: <Wart>  # ADR-nnnn why'"
          else if (!Adr.matcher(m.group("why")).find()) problems += s"$ListFile:${i + 1}: '$line' names no ADR"
          else listed((m.group("path"), m.group("wart"))) += 1
        }
      }

    val found = scalaFiles(root).flatMap { file =>
      val path = root.relativize(file).toString.replace('\\', '/')
      val annotations = Annotation.matcher(read(file))
      Iterator.continually(annotations.find()).takeWhile(identity).flatMap { _ =>
        val warts = Wart.matcher(annotations.group(1))
        Iterator.continually(warts.find()).takeWhile(identity).map(_ => (path, warts.group(1))).toList
      }.toList
    }.groupBy(identity).map { case (k, v) => k -> v.size }

    (found.keySet ++ listed.keySet).toList.sorted.foreach { case key @ (path, wart) =>
      val inSource = found.getOrElse(key, 0)
      val inList = listed(key)
      if (inSource > inList)
        problems += s"$path suppresses the wart $wart ${inSource - inList} time(s) more than $ListFile lists: remove the" +
          s" suppression, or, with the person's yes, add '$path: $wart  # ADR-nnnn why' per suppression"
      if (inList > inSource)
        problems += s"$ListFile lists '$path: $wart' ${inList - inSource} time(s) more than the source suppresses it:" +
          " the suppression is gone, delete the line so the list only shrinks"
    }

    val all = problems.result()
    assert(all.isEmpty, "WartRemover suppressions and their list disagree:\n" + all.mkString("\n"))
  }

  private def scalaFiles(root: Path): List[Path] = {
    val walk = Files.walk(root)
    try
      walk.iterator().asScala.toList.filter { p =>
        val parts = root.relativize(p).iterator().asScala.map(_.toString).toList
        p.toString.endsWith(".scala") && !parts.exists(d => d.startsWith(".") || Skipped(d))
      }
    finally walk.close()
  }

  /** A file as UTF-8 text; readAllBytes, not Files.readString, so the test also builds for a Java 8 target. */
  private def read(file: Path): String = new String(Files.readAllBytes(file), java.nio.charset.StandardCharsets.UTF_8)

  private def repositoryRoot(): Path = {
    val fromEnvironment = System.getenv("WART_REPOSITORY_ROOT")
    if (fromEnvironment != null && fromEnvironment.nonEmpty) Paths.get(fromEnvironment)
    else
      Iterator
        .iterate(Paths.get("").toAbsolutePath)(_.getParent)
        .takeWhile(_ != null)
        .find(dir => Files.exists(dir.resolve(".git")))
        .getOrElse(throw new IllegalStateException("no repository root above the test's folder; set WART_REPOSITORY_ROOT"))
  }
}
