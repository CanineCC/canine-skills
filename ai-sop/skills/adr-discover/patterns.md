# Architecture patterns: how to see them, what they decide, how each decision is checked

`adr-discover` step 2 probes for every pattern below. A pattern is **present** when its signals show it is used on purpose
(several cases, named consistently), not when one file happens to match. For a present pattern, each decision listed is a
candidate ADR: count the cases that keep it and the cases that break it, as for any other decision. Each decision names
the strongest check it can have; `adr-enforce` picks the rung the language allows (the language file says how).

Signals are starting points, not proof: read a few of the matched files before calling a pattern present. Run them as
`git ls-files | grep -iE '<names>'` for names and `git grep -n -iE '<code>'` for code.

## Domain-driven design

Signals: names `domain/`, `aggregate`, `valueobject`, `entity`, `boundedcontext`, `/contexts/`, `ubiquitous`; code
`AggregateRoot`, `IDomainEvent`, `DomainEvent`, `ValueObject`, `record` types wrapping one primitive (`OrderId`), methods
that raise events (`Raise(`, `AddDomainEvent(`, `Apply(`), repositories named per aggregate.

Decisions:
- **Bounded contexts do not reach into each other.** Each context is a module; another context's types are used only
  through its published contract (integration events, an API, a contracts package). Checked by an architecture rule per
  context pair (`forbid path:Contexts/Billing/ -> Shipping.Domain`) or a dependency test over modules.
- **The domain model uses no infrastructure.** No database, HTTP, messaging, serializer or framework types under the domain
  folder. Checked by an analyzer or architecture rule (`forbid path:<Domain>/ -> <persistence and framework namespaces>`).
- **An aggregate is changed only through its own methods.** No public setters on aggregate state; other code calls
  behaviour, not fields. Checked by an architecture test (aggregate types have no public setters) or an analyzer.
- **One transaction changes one aggregate.** Other aggregates react to its domain events. Checked by a behaviour test on
  the unit of work or a review-only rule with the reason when the code cannot see transactions.
- **Aggregates refer to each other by id, not by reference.** Checked by an architecture test (no aggregate type has a field
  or property of another aggregate type).
- **Value objects are immutable and compare by value.** Checked by an architecture test (value object types are records or
  have no setters) or the compiler (record types).
- **Domain events and integration events are different types.** A domain event is internal to its bounded context, named
  in the domain's language, carries domain types and is handled in the same process and transaction. An integration event
  is a published contract for other contexts or systems: versioned, made of primitives and contract types only, never a
  domain type, sent after the transaction commits (an outbox where messages must not be lost). Checked by architecture
  rules: domain events never reach the message bus (`forbid path:<Domain>/ -> <bus namespace>`, and the publisher accepts
  only the integration event base type); the contracts folder uses nothing from the domain
  (`forbid path:<Contracts>/ -> <Domain namespace>`); a test that every integration event has a version.
- **The ubiquitous language is the code's language.** Review-only, with the reason: no check reads meaning; a glossary in
  the ADR lets a reviewer and the agent use the same words.

## Vertical slice architecture

Signals: names `features/`, `slices/`, `usecases/` with one folder per feature holding its request, handler, validator,
endpoint and tests together; code using a mediator (`IRequest`, `IRequestHandler`, `ISender`, `MediatR`, `Wolverine`,
minimal API endpoints registered per feature); few or no shared `Services/` or `Repositories/` folders.

Decisions:
- **A feature lives in one folder.** Its endpoint, request, handler, validation and read or write model sit together;
  nothing of it lives in a shared layer folder. Checked by an architecture test (every handler's namespace is under
  `Features.<Name>`, and its request type is in the same namespace).
- **Slices do not call each other.** A slice uses nothing from another slice; what two slices share moves to a named shared
  module, deliberately. Checked by an architecture test over all slice pairs (generated per feature folder) or a rule per
  pair where the language's analyzer takes one.
- **Shared code is small and named.** The shared module holds only cross-cutting pieces (persistence context, result
  types, auth); domain logic in it is a breach. Checked by review-only with a size count in the ADR, or an architecture
  rule that shared code uses no feature namespace.
- **One request, one handler.** Checked by an architecture test (each request type has exactly one handler).
- **Each slice owns its tests.** Tests for a feature sit in a matching feature folder. Checked by the test-layout standard.

## Event sourcing

Signals: names `events/`, `eventstore`, `projections/`, `snapshots/`; code `Apply(`, `When(`, `AppendToStream`,
`AggregateStream`, `StartStream`, libraries such as Marten, EventStoreDB, Axon, Eventuous, Akka.Persistence, Commanded;
tables or streams named `mt_events`, `events`, `streams`.

Decisions:
- **State is derived from events, never stored and changed in place.** An event-sourced aggregate is loaded by replaying
  its stream; no code updates its state rows directly. Checked by an architecture rule (event-sourced modules use no
  ORM change tracking or direct SQL on those tables) and a behaviour test that loads the aggregate from events.
- **Events are immutable facts in the past tense.** Never edited or deleted; a correction is a new event. Checked by an
  architecture test (event types are records with no setters, names in the past tense) and review-only for history edits.
- **Event schemas are versioned; an old event still loads.** Changing an event adds a version or an upcaster. Checked by a
  behaviour test that loads a stored sample of every event version.
- **Apply methods are pure.** No I/O, no clock, no random in `Apply`/`When`. Checked by an analyzer or architecture rule
  (event appliers use no clock, I/O or service types).
- **Projections are rebuildable from the events.** Checked by a behaviour test that rebuilds each projection and compares.

## Event-driven

Signals: names `messaging/`, `consumers/`, `handlers/`, `subscribers/`, `outbox/`, `inbox/`; code `IConsumer`,
`IHandleMessages`, `Publish(`, `Subscribe(`, `@KafkaListener`, `@RabbitListener`, `MassTransit`, `NServiceBus`,
`Rebus`, `Kafka`, `RabbitMQ`, `SQS`, `ServiceBus`, `NATS`.

Decisions:
- **A message is published only after the state change commits.** An outbox (or the broker's transactional send) where a
  lost message would hurt. Checked by an architecture rule (handlers publish through the outbox type, never the bus
  client directly).
- **Every consumer is idempotent.** The same message delivered twice changes nothing more. Checked by a behaviour test
  per consumer that delivers a message twice.
- **Messages are contracts.** Versioned, primitives and contract types only, in a contracts module. Checked by an
  architecture rule (the contracts module uses no domain or persistence types) and a test that every message has a version.
- **Ordering and retries are explicit.** Which messages need order, how many retries, where poison messages go. Checked by
  review-only with the reason, plus configuration tests where the library allows.

## CQRS

Signals: names `commands/`, `queries/`, `readmodels/`, `writemodel/`; types ending in `Command`, `Query`,
`CommandHandler`, `QueryHandler`; separate read and write stores or contexts.

Decisions:
- **A query changes nothing.** Query handlers have no write access: no unit of work, no repository save, no command send.
  Checked by an architecture rule (query namespaces use no write-side types).
- **A command returns no read data.** It returns an id or a result, not a view. Checked by an architecture test on command
  handler return types.
- **The read side is shaped for its reader.** Read models are built for the screen or caller that reads them; the write
  model is not queried for display. Checked by an architecture rule (read endpoints use no write-model types).

## CRUD

Signals: controllers or endpoints mapping straight to entity create, read, update and delete; generic repositories
(`IRepository<T>`, `GenericRepository`); ORM entities returned from endpoints; scaffolded code.

Decisions:
- **Where CRUD is the design, it is written down.** A module that is data entry with little behaviour is fine as CRUD; the
  ADR names those modules so the pattern does not spread to modules with real rules. Checked by an architecture rule that
  generic repositories are used only in the named modules.
- **Entities do not leave the service.** Endpoints return request and response types, not ORM entities, so the schema is
  not the public contract. Checked by an architecture test (no endpoint returns or accepts an entity type).
- **Validation sits at the edge, once.** Checked by an architecture test that every write endpoint's request has a
  validator, where the framework makes that visible.

## View models and read models

Signals: names `viewmodels/`, `readmodels/`, `projections/`, `dto/`, `responses/`; types ending in `ViewModel`,
`ReadModel`, `Projection`, `Dto`, `Response`; materialised views; projection libraries.

Decisions:
- **A screen or endpoint reads one model built for it.** No composing of several reads at request time, no loops of queries
  per item, no counting over raw data while rendering. Checked by an architecture rule (page or endpoint code uses only its
  own read model and no repositories) and a performance test with a time budget on realistic data.
- **A read model holds what its reader shows, nothing more.** A change to a screen is a change to its read model in the same
  commit. Checked by review-only with the reason, or a test comparing the model's fields with what the view binds.
- **Projections are kept up to date by the events or changes they follow, and can be rebuilt.** Checked by a behaviour test
  that rebuilds a projection and compares it with the incrementally built one.
- **View models carry no behaviour and no domain types.** Checked by an architecture rule (view model namespaces use no
  domain or persistence types).

## Layered, clean, hexagonal and onion

Signals: folders or projects named `Domain`, `Application`, `Infrastructure`, `Presentation`, `Web`, `Api`, `Core`,
`Ports`, `Adapters`; interfaces in the inner layer implemented in the outer one.

Decisions:
- **Dependencies point inward.** Each layer uses only the layers inside it. Checked by the compiler (project references) and
  an architecture rule per forbidden direction.
- **Ports are defined inside, adapters outside.** Checked by an architecture test (interfaces the application uses live in
  the application or domain; their implementations live in infrastructure).
- **The outermost layer composes, it does not decide.** Controllers and endpoints hold no business rules. Checked by
  review-only with a size count, or an architecture rule that endpoints use only application types.

## Patterns that pull apart

Two patterns that each answer the same question differently, found in the same part of the code, are a split: the code has
not decided. This holds whatever the ratio: 36 of 42 one way is still a split when the other 6 use a different pattern
for the same job; the ratio shapes your recommendation, not whether the person is asked. Never pick one silently and
never write both as accepted decisions. Open a discussion with the person, one
split at a time:

1. The evidence for each side: the counts, and two or three files of each.
2. What each way costs and gives here, in this codebase's terms.
3. Your recommendation and why, or "either is defensible" if it is.
4. Whether the two can be kept apart deliberately instead (each confined to named modules), and what that rule would be.

The answer decides the ADRs: the chosen way becomes a decision (discovered where the code mostly keeps it, a target from
`adr-target` where it does not), the other way's cases become its exceptions to shrink, or the confinement becomes the
rule. Without a person present, write the question and your recommendation where the run reports its questions, take the
recommendation, and mark the ADR's Context "decided without the person".

The usual splits:
- **CRUD and CQRS in the same module.** Some writes go through commands, others update entities directly; some reads come
  from read models, others from the write model.
- **Event sourcing and CRUD on the same data.** An aggregate rebuilt from events whose tables are also updated in place.
- **Vertical slice and layered.** Feature folders beside shared `Services/` and `Repositories/` layers holding the same kind
  of logic.
- **Domain events published as integration events.** Internal domain types sent on the bus, so other systems couple to the
  domain model.
- **Rich domain model and anaemic entities with service logic.** Aggregates with behaviour beside entities whose rules live
  in services.
- **Shared read paths and one read model per screen.** Some screens read their own model, others compose several reads.
- **Synchronous calls and events for the same interaction.** One context both calls another directly and reacts to its
  events for the same change.
