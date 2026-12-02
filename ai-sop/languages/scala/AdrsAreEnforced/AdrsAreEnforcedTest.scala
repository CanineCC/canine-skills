package com.example.architecture

import java.nio.file.{Files, Path, Paths}
import java.util.regex.Pattern
import scala.jdk.CollectionConverters._

/** Every accepted architecture decision names what enforces it, and what it names exists.
  *
  * Reads each ADR in `AdrFolder` and its status in any common form ("Status: Accepted", "**Status:** Accepted", a
  * "## Status" heading, a table row "| **Status** | Accepted |", or "status:" in front matter); an ADR whose status
  * cannot be read fails. For an accepted one, takes the lines under its "## Enforced by", or, for an adopted ADR kept in
  * its own format, under its file name in the register `Register`, of the form "- `kind`: `path` ...", and fails when
  * there are none, a kind is unknown, a path does not exist ("path:line" and "path#Name" are read as "path"), or a
  * review-only line gives no reason. Proposed and superseded decisions are not checked; README.md, template* and the
  * register are not ADRs.
  *
  * The root is the environment variable ADR_REPOSITORY_ROOT, else the nearest folder with a .git above the working
  * directory. Copy this file into the existing test project (munit); set the package line and `AdrFolder`.
  */
class AdrsAreEnforcedTest extends munit.FunSuite {

  /** The ADR folder, from the repository root. */
  val AdrFolder = "docs/adr"

  /** The register for adopted ADRs whose text stays as it was: "## <file name>" then its lines. */
  val Register = "enforced-by.md"

  val Kinds = List("compile", "analyzer", "architecture-test", "behaviour-test", "review-only")
  private val Line = Pattern.compile("^- `(?<kind>[a-z-]+)`:\\s*(?<rest>.*)$")
  private val FirstPath = Pattern.compile("^`(?<path>[^`]+)`")
  private val StatusForms = List(
    "^\\*{0,2}Status:?\\*{0,2}:?\\s*\\*{0,2}(?<s>[A-Za-z]+)", // Status: X, **Status:** X, **Status**: X
    "^#{2,3}\\s*Status\\s*$\\s*^\\s*\\*{0,2}(?<s>[A-Za-z]+)", // ## Status, then the value on its own line
    "^\\|\\s*\\*{0,2}Status\\*{0,2}\\s*\\|\\s*\\*{0,2}(?<s>[A-Za-z]+)", // a table row: | **Status** | Accepted |
    "\\A---\\s*$.*?^status:\\s*\"?(?<s>[A-Za-z]+)" // front matter
  ).map(Pattern.compile(_, Pattern.MULTILINE | Pattern.DOTALL | Pattern.CASE_INSENSITIVE))

  test("every accepted decision names an enforcement that exists") {
    val root = repositoryRoot()
    val folder = root.resolve(AdrFolder)
    assert(Files.isDirectory(folder), s"no ADR folder at $AdrFolder: set AdrFolder at the top of this test")

    val registerPath = folder.resolve(Register)
    val register = if (Files.exists(registerPath)) read(registerPath) else ""
    val listing = Files.list(folder)
    val adrs =
      try listing.iterator().asScala.toList.filter(_.getFileName.toString.endsWith(".md")).sortBy(_.getFileName.toString)
      finally listing.close()
    val problems = adrs.flatMap { adr =>
      val name = adr.getFileName.toString
      val lower = name.toLowerCase
      if (name == Register || lower == "readme.md" || lower.startsWith("template")) Nil
      else check(root, name, read(adr), register)
    }
    assert(problems.isEmpty, "Decisions without a working enforcement:\n" + problems.mkString("\n"))
  }

  private def check(root: Path, name: String, text: String, register: String): List[String] =
    statusOf(text) match {
      case None => List(s"$name: its status cannot be read (write 'Status: Accepted', or Proposed, Superseded)")
      case Some(status) if !status.startsWith("accepted") => Nil
      case Some(_) =>
        val own = section(text, "Enforced by")
        val lines = if (own.nonEmpty) own else section(register, Pattern.quote(name))
        if (lines.isEmpty) List(s"$name: accepted, but no line under '## Enforced by'")
        else lines.flatMap(line => checkLine(root, name, line))
    }

  private def checkLine(root: Path, name: String, line: String): Option[String] = {
    val m = Line.matcher(line)
    lazy val kind = m.group("kind")
    lazy val rest = m.group("rest").trim
    if (!m.matches()) Some(s"$name: '$line' is not '- `kind`: `path` ...'")
    else if (!Kinds.contains(kind)) Some(s"$name: unknown kind '$kind' (one of ${Kinds.mkString(", ")})")
    else if (kind == "review-only") {
      if (rest.length < 20 || rest.toLowerCase.contains("not yet enforced"))
        Some(s"$name: review-only needs the reason no check can decide it and what a reviewer looks for")
      else None
    } else {
      val path = FirstPath.matcher(rest)
      if (!path.find()) Some(s"$name: '$kind' names no file or setting in backticks")
      else {
        val file = path.group("path").replaceAll("[:#].*$", "")
        if (Files.exists(root.resolve(file))) None
        else Some(s"$name: '$kind' names $file, which does not exist")
      }
    }
  }

  /** The "- " lines under the level-2 heading whose text matches `heading` (a regex). */
  private def section(text: String, heading: String): List[String] = {
    val m = Pattern
      .compile("^## " + heading + "\\s*$(?<body>.*?)(?=^## |\\z)", Pattern.MULTILINE | Pattern.DOTALL)
      .matcher(text)
    if (!m.find()) Nil
    else m.group("body").split("\n").toList.map(_.replaceAll("\\s+$", "")).filter(_.startsWith("- "))
  }

  /** The status in any common form, lower-cased, or None when none can be read. */
  private def statusOf(text: String): Option[String] =
    StatusForms.iterator.map(_.matcher(text)).collectFirst { case m if m.find() => m.group("s").toLowerCase }

  /** A file as UTF-8 text; readAllBytes, not Files.readString, so the test also builds for a Java 8 target. */
  private def read(file: Path): String = new String(Files.readAllBytes(file), java.nio.charset.StandardCharsets.UTF_8)

  private def repositoryRoot(): Path = {
    val fromEnvironment = System.getenv("ADR_REPOSITORY_ROOT")
    if (fromEnvironment != null && fromEnvironment.nonEmpty) Paths.get(fromEnvironment)
    else
      Iterator
        .iterate(Paths.get("").toAbsolutePath)(_.getParent)
        .takeWhile(_ != null)
        .find(dir => Files.exists(dir.resolve(".git")))
        .getOrElse(throw new IllegalStateException("no repository root above the test's folder; set ADR_REPOSITORY_ROOT"))
  }
}
