package com.example.specs

import java.nio.file.{Files, Path, Paths}
import java.util.regex.Pattern
import scala.jdk.CollectionConverters._

/** The specs and their scenarios agree, so "done" can be checked: every example of an agreed spec is proved by exactly
  * one scenario, every scenario proves an example that exists, in the spec of its own feature package, and no feature
  * has scenarios while its spec still has open questions. It also holds the layout: every test in the specs project
  * carries an `Example` tag, and every scenario sits in a feature package.
  *
  * A spec is docs/specs/<feature>.md with "Status: Draft" or "Status: Agreed", examples as "### Example ORD-1: ..." and
  * open questions as "- [ ] ..." (answered: "- [x] ... answer") under "## Open questions". A feature is a package
  * directly below the package of `Example`: the package `ordercancellation` (or `order_cancellation`) belongs to
  * order-cancellation.md. Scenarios are the tests of the munit suites compiled into this project's test classes (the
  * folder that holds `Example`); each suite is created to read its tests, none is run.
  *
  * The root is the environment variable SPEC_REPOSITORY_ROOT, else the nearest folder with a .git above the working
  * directory. Copy this file next to `Example` in the specs project; set `SpecFolder`.
  */
class SpecsMatchTheirExamplesTest extends munit.FunSuite {
  import SpecsMatchTheirExamplesTest.{Scenario, Spec}

  /** The spec folder, from the repository root. */
  val SpecFolder = "docs/specs"

  private val ExampleId = Pattern.compile("^### Example (?<id>[A-Z][A-Z0-9]*-\\d+):", Pattern.MULTILINE)
  private val OpenQuestion = Pattern.compile("^- \\[ \\] (?<q>.+)$", Pattern.MULTILINE)
  private val Status = Pattern.compile("^Status:\\s*(?<s>\\w+)", Pattern.MULTILINE)

  test("every agreed example has one scenario and every scenario an example") {
    val specs = readSpecs()
    val (scenarios, layout) = readScenarios()
    val problems = List.newBuilder[String]
    problems ++= layout

    scenarios.groupBy(_.id).toList.sortBy(_._1).foreach { case (id, group) =>
      if (group.size > 1)
        problems += s"$id is proved by ${group.size} scenarios (${group.map(_.name).mkString(", ")}): one example, one scenario"
      group.foreach { s =>
        specs.find(_.examples.contains(id)) match {
          case None => problems += s"${s.name} proves $id, which no spec in $SpecFolder holds"
          case Some(home) if !same(home.name, s.feature) =>
            problems += s"${s.name} proves $id from ${home.name}.md, but sits in the feature package ${s.feature}"
          case _ =>
        }
      }
    }

    specs.foreach { spec =>
      val built = scenarios.exists(s => same(spec.name, s.feature))
      if (spec.openQuestions.nonEmpty && (spec.status == "Agreed" || built))
        problems += s"${spec.name}.md has open questions (${spec.openQuestions.mkString("; ")}): answer them before it is agreed or built"
      if (spec.status == "Agreed")
        spec.examples.filterNot(id => scenarios.exists(_.id == id)).foreach { id =>
          problems += s"$id in ${spec.name}.md has no scenario"
        }
    }

    val all = problems.result()
    assert(all.isEmpty, "Specs and scenarios disagree:\n" + all.mkString("\n"))
  }

  private def same(specName: String, featurePackage: String): Boolean =
    specName.replaceAll("[-_]", "").equalsIgnoreCase(featurePackage.replaceAll("[-_]", ""))

  private def readSpecs(): List[Spec] = {
    val folder = repositoryRoot().resolve(SpecFolder)
    if (!Files.isDirectory(folder)) Nil
    else {
      val listing = Files.list(folder)
      val files =
        try listing.iterator().asScala.toList.filter(_.toString.endsWith(".md")).sortBy(_.toString)
        finally listing.close()
      files.map { f =>
        val text = read(f)
        val questions = text.indexOf("## Open questions")
        val open = if (questions < 0) Nil else all(OpenQuestion, text.substring(questions), "q").map(_.trim)
        val status = Status.matcher(text)
        Spec(
          f.getFileName.toString.stripSuffix(".md"),
          if (status.find()) status.group("s") else "Agreed",
          all(ExampleId, text, "id"),
          open
        )
      }
    }
  }

  private def all(pattern: Pattern, text: String, group: String): List[String] = {
    val m = pattern.matcher(text)
    Iterator.continually(m.find()).takeWhile(identity).map(_ => m.group(group)).toList
  }

  /** The scenarios of this project's munit suites, and the layout problems: a test without an id, or outside a feature. */
  private def readScenarios(): (List[Scenario], List[String]) = {
    val root = classOf[Example].getPackage.getName
    val classes = Paths.get(classOf[Example].getProtectionDomain.getCodeSource.getLocation.toURI)
    val walk = Files.walk(classes)
    val names =
      try
        walk.iterator().asScala.toList
          .map(p => classes.relativize(p).toString.replace('\\', '/'))
          .filter(n => n.endsWith(".class") && !n.contains("$"))
          .map(_.stripSuffix(".class").replace('/', '.'))
          .sorted
      finally walk.close()
    val suites = names
      .map(Class.forName(_, false, classOf[Example].getClassLoader))
      .filter(c => classOf[munit.Suite].isAssignableFrom(c) && c != classOf[SpecsMatchTheirExamplesTest])
      .filterNot(c => java.lang.reflect.Modifier.isAbstract(c.getModifiers))
    val found = suites.flatMap { c =>
      val pkg = c.getPackage.getName
      val feature = if (pkg.startsWith(root + ".")) pkg.substring(root.length + 1).split('.').head else ""
      val suite = c.getDeclaredConstructor().newInstance().asInstanceOf[munit.Suite]
      suite.munitTests().toList.map { t =>
        val name = s"${c.getSimpleName}: ${t.name}"
        t.tags.collectFirst { case e: Example => e.id } match {
          case None => Left(s"$name is a scenario without an example id: tag it .tag(Example(\"<id>\")) with the example it proves")
          case Some(_) if feature.isEmpty =>
            Left(s"$name sits outside a feature package: move it into the package of its feature, below $root")
          case Some(id) => Right(Scenario(id, name, feature))
        }
      }
    }
    (found.collect { case Right(s) => s }, found.collect { case Left(p) => p })
  }

  /** A file as UTF-8 text; readAllBytes, not Files.readString, so the test also builds for a Java 8 target. */
  private def read(file: Path): String = new String(Files.readAllBytes(file), java.nio.charset.StandardCharsets.UTF_8)

  private def repositoryRoot(): Path = {
    val fromEnvironment = System.getenv("SPEC_REPOSITORY_ROOT")
    if (fromEnvironment != null && fromEnvironment.nonEmpty) Paths.get(fromEnvironment)
    else
      Iterator
        .iterate(Paths.get("").toAbsolutePath)(_.getParent)
        .takeWhile(_ != null)
        .find(dir => Files.exists(dir.resolve(".git")))
        .getOrElse(throw new IllegalStateException("no repository root above the test's folder; set SPEC_REPOSITORY_ROOT"))
  }
}

object SpecsMatchTheirExamplesTest {
  final case class Spec(name: String, status: String, examples: List[String], openQuestions: List[String])
  final case class Scenario(id: String, name: String, feature: String)
}
