# ADR: Curio is a corporate LMS, not a course marketplace

- **Status:** Accepted
- **Date:** 2026-12-09
- **Supersedes in part:** `database_adr.md` (the purchase flow, the cart, `orders` and
  `order_items`) and `dynamodb_adr.md` (the cart table). The rest of both records stands.

## Context

Curio started as a Udemy-style course marketplace: learners browsed a catalog, added
courses to a cart, and bought them. `database_adr.md` built the data model around that
purchase flow: a DynamoDB cart with a TTL, and `orders`, `order_items` and
`enrollments` written in one Aurora transaction at checkout.

While building the web tier I decided what kind of product Curio should be. Two
models were on the table:

- **A marketplace:** anyone picks a course and pays for it, learning is self-paced, and
  nobody tracks the learner.
- **A corporate learning management system (LMS):** a company trains its own
  employees. Administrators and managers assign courses with due dates, learners work
  through what is assigned to them, instructors grade assignments, and managers see who
  has completed what.

The schema already contained the LMS half (`enrollments`, `assignments`,
`submissions`, `grades`), so a hybrid was possible too.

## Decision

I will build Curio as a corporate LMS. Courses are assigned, not bought, so there is no
cart, order or price.

Concretely:

- Aurora migration `b7e4c2a91f30` drops `orders` and `order_items` and the
  `enrollments.order_id` column that pointed to them.
- `enrollments` becomes an **assignment**: it records who assigned the course
  (`assigned_by`), when (`assigned_at`), when it is due (`due_date`), and when it was
  finished (`completed_at`). Its `status` values are `assigned`, `in_progress` and
  `completed`, with `assigned` as the default.
- New `groups` and `group_members` tables let a manager assign a course to a whole team
  at once.
- The DynamoDB cart table is removed, and `price` is removed from the catalog.
- Roles are `learner`, `instructor`, `manager` and `admin` (Cognito groups). Every page
  requires sign-in.

The full schema is in `docs/schema.md` and the runtime flows in `docs/data-flows.md`.

### Alternatives rejected

- **Keep the marketplace.** It is a well-understood model, but most of what I want to
  learn on the data side (due dates, group assignment, gradebooks, completion reporting)
  is LMS work. A marketplace also pushes toward payments, which are out of scope and
  would stay a stub.
- **A hybrid (sell courses and also track them).** This is what the original schema
  allowed. I rejected it because every feature would need two paths (bought vs
  assigned), the course page would carry two meanings, and the purchase tables would be
  dead weight with no real payment behind them.

## Consequences

- **Less to build and secure:** no cart, checkout or price handling, and no
  post-purchase work. The `orders` and `order_items` tables, the cart table and the
  checkout step in the roadmap are gone.
- **Sign-in becomes the next prerequisite.** "My assigned courses" cannot exist without
  knowing who the user is, so Cognito moves ahead of most features. It also replaces the
  temporary IP allowlist on the public ALB with real authentication.
- **The one-transaction rule moves.** Before, checkout wrote an order and its
  enrollments together. Now assigning a course to a group writes one enrollment per
  member in one transaction, so a team is either fully assigned or not at all.
- **Re-assigning is an update, not a duplicate.** The unique constraint on
  `enrollments (user_id, course_id)` stays, so assigning the same course twice updates
  the due date.
- **Reporting is a first-class feature.** Completion reports and the gradebook are SQL
  over `enrollments`, `assignments`, `submissions` and `grades`, which strengthens the
  case in `database_adr.md` for Aurora over an all-DynamoDB design.
- **Data loss on the dropped tables.** Any rows in `orders` and `order_items` are gone.
  The migration's `downgrade()` restores the table structure, not the data. In dev the
  tables held only test data.
- **It is a generic design.** Curio is modelled on a generic corporate LMS built from
  public AWS patterns, not on any real company's internal training system.
