package com.example.specs;

import java.lang.annotation.ElementType;
import java.lang.annotation.Retention;
import java.lang.annotation.RetentionPolicy;
import java.lang.annotation.Target;

/**
 * The spec example a scenario proves: {@code @Test @Example("ORD-1")}. The id is the one after "### Example" in the
 * feature's spec (docs/specs/&lt;feature&gt;.md). Put this file in the root package of the specs module; every feature is
 * a package directly below it.
 */
@Retention(RetentionPolicy.RUNTIME)
@Target(ElementType.METHOD)
public @interface Example {
    String value();
}
