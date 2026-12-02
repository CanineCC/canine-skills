package com.example.specs

/**
 * The spec example a scenario proves: `@Test @Example("ORD-1")` on the scenario's function. The id is the one after
 * "### Example" in the feature's spec (docs/specs/<feature>.md). Put this file in the root package of the specs module;
 * every feature is a package directly below it.
 */
@Retention(AnnotationRetention.RUNTIME)
@Target(AnnotationTarget.FUNCTION)
annotation class Example(val value: String)
