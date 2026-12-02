package com.example.specs

/** The spec example a scenario proves: `test("when cancelled it is refunded in full".tag(Example("ORD-1"))) { ... }`.
  * The id is the one after "### Example" in the feature's spec (docs/specs/<feature>.md). A munit tag, so one example
  * runs by its id: `sbt 'specs/testOnly -- --include-tags=ORD-1'`. Put this file in the root package of the specs
  * project; every feature is a package directly below it.
  */
final class Example(val id: String) extends munit.Tag(id)

object Example {
  def apply(id: String): Example = new Example(id)
}
