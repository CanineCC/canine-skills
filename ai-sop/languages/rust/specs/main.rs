//! The scenarios: one module per feature, a folder named after its spec in snake case (`docs/specs/order-cancellation.md`
//! is `order_cancellation/`), one test per example, its name starting with the example id (`fn ord_1_...`).
//! Scenarios use the system only through its public entry. Run one: `cargo test --test specs ord_1_`.

mod specs_match_their_examples;

// mod order_cancellation;
