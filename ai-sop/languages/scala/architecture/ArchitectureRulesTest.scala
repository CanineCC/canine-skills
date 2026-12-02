package com.example.architecture

import com.tngtech.archunit.ArchConfiguration
import com.tngtech.archunit.core.domain.JavaClasses
import com.tngtech.archunit.core.importer.{ClassFileImporter, ImportOption, Location}
import com.tngtech.archunit.lang.ArchRule
import com.tngtech.archunit.lang.syntax.ArchRuleDefinition.noClasses
import com.tngtech.archunit.library.freeze.FreezingArchRule
import java.nio.file.{Files, Path, Paths}
import java.util.Properties
import java.util.regex.Pattern
import scala.jdk.CollectionConverters._

/** The architecture decisions this code keeps, as ArchUnit rules over the compiled classes. Each rule ends in
  * `.because("ADR-nnnn why")`: the failure message then names the decision. Today's breaches are frozen: ArchUnit keeps
  * them, one line per breach, in the store folder set in `archunit.properties` (`architecture-exceptions`, relative to
  * the working directory: the project folder when the tests are forked), and fails on any breach not in it. With
  * `freeze.store.default.allowStoreUpdate=false` a frozen breach that no longer occurs fails too, so the list can only
  * shrink.
  *
  * Copy this file and `archunit.properties` (into `src/test/resources`) into the test project that has every module of
  * the system on its classpath; set the package line, `RootPackage` and `Rules`. Freeze today's breaches once with
  * `-Darchunit.freeze.store.default.allowStoreCreation=true -Darchunit.freeze.store.default.allowStoreUpdate=true`
  * (both: ArchUnit writes a new store as an update) and commit the store folder.
  */
class ArchitectureRulesTest extends munit.FunSuite {
  import ArchitectureRulesTest._

  rules.zipWithIndex.foreach { case (rule, i) =>
    test(s"${i + 1}. ${decision(rule)}")(holds(rule))
  }

  test("every frozen store belongs to a rule") {
    val storedRules = store.resolve("stored.rules")
    if (Files.exists(storedRules)) {
      val descriptions = rules.map(_.getDescription).toSet
      val orphans = read(storedRules).stringPropertyNames().asScala.toList.sorted.filterNot(descriptions)
      assert(
        orphans.isEmpty,
        s"Frozen breaches for a rule that is no longer in Rules (its text changed or it was removed); delete its line from" +
          s" $storedRules and its file, then freeze again only if the rule is new:\n" + orphans.mkString("\n")
      )
    }
  }
}

object ArchitectureRulesTest {

  /** The system's own code: every class under this package in a class folder on this test project's classpath. */
  val RootPackage = "com.example"

  /** One rule per decision; each names its ADR in because(...). A def: ArchUnit's configuration is read first. */
  def Rules: List[ArchRule] = List(
    noClasses().that().resideInAPackage("..domain..")
      .should().dependOnClassesThat().resideInAPackage("..infrastructure..")
      .because("ADR-0002 the domain depends on nothing outward"),
    noClasses().should().callMethod(classOf[java.time.LocalDateTime], "now")
      .because("ADR-0003 time comes from the injected java.time.Clock"),
    noClasses().that().resideInAPackage("..web..")
      .should().dependOnClassesThat().resideInAPackage("java.sql..")
      .because("ADR-0004 the web layer reaches the database only through a repository")
  )

  private lazy val rules = Rules

  /** Test classes and dependency jars are not the system's code. sbt keeps each module's classes in a folder. */
  private val SystemCode: ImportOption = (location: Location) =>
    !location.contains("/test-classes/") && !location.contains("/test-backend/") && !location.isJar && !location.isArchive

  lazy val classes: JavaClasses = new ClassFileImporter().withImportOption(SystemCode).importPackages(RootPackage)

  private val Adr = Pattern.compile("because (ADR-\\d+[^\\n]*)")

  def holds(rule: ArchRule): Unit = {
    if (!Adr.matcher(rule.getDescription).find())
      throw new AssertionError(s"'${rule.getDescription}' names no ADR: end it with .because(\"ADR-nnnn why\")")
    try FreezingArchRule.freeze(rule).check(classes)
    catch {
      // ArchUnit's store exceptions are not public. With creation and updates off they mean: there is no store yet,
      // the rule has none, or a frozen breach is gone.
      case e: RuntimeException
          if Set("StoreUpdateFailedException", "StoreInitializationFailedException")(e.getClass.getSimpleName) =>
        if (frozenFile(rule).isEmpty)
          throw new AssertionError(
            s"${decision(rule)}: this rule has no frozen store (a new or reworded rule). Freeze today's breaches once" +
              " with -Darchunit.freeze.store.default.allowStoreCreation=true" +
              s" -Darchunit.freeze.store.default.allowStoreUpdate=true, read the new lines, commit $store"
          )
        throw new AssertionError(
          s"${decision(rule)}: a frozen breach no longer occurs, so the exceptions must shrink. Delete these lines from" +
            s" its file in $store (or run once with -Darchunit.freeze.store.default.allowStoreUpdate=true and commit the" +
            " result):\n" + stale(rule).mkString("\n")
        )
    }
  }

  /** The frozen lines of a rule that match no breach today (line and lambda numbers ignored). */
  def stale(rule: ArchRule): List[String] = frozenFile(rule) match {
    case None => Nil
    case Some(file) =>
      val now = rule.evaluate(classes).getFailureReport.getDetails.asScala.map(withoutNumbers).toSet
      Files.readAllLines(store.resolve(file)).asScala.toList.filter(l => l.trim.nonEmpty && !now(withoutNumbers(l)))
  }

  /** The store file that holds a rule's frozen breaches, or None when the rule has none. */
  def frozenFile(rule: ArchRule): Option[String] = {
    val storedRules = store.resolve("stored.rules")
    if (Files.exists(storedRules)) Option(read(storedRules).getProperty(rule.getDescription)) else None
  }

  def withoutNumbers(line: String): String = line.replaceAll(":\\d+\\)", ")").replaceAll("\\$\\d+", "\\$")

  def decision(rule: ArchRule): String = {
    val m = Adr.matcher(rule.getDescription)
    if (m.find()) m.group(1) else rule.getDescription
  }

  def store: Path =
    Paths.get(ArchConfiguration.get().getPropertyOrDefault("freeze.store.default.path", "archunit_store"))

  def read(file: Path): Properties = {
    val properties = new Properties()
    val reader = Files.newBufferedReader(file)
    try properties.load(reader)
    finally reader.close()
    properties
  }
}
