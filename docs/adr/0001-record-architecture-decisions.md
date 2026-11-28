# 1. Record architecture decisions

- **Status:** Accepted
- **Date:** 2026-11-25

## Context
ShopFlow is a learning and portfolio project for solutions architecture and DevOps. The reasoning behind each choice (why one data store over another, which DR pattern, how the pipeline authenticates) matters as much as the implementation, both for my own learning and for anyone reading the repository. That reasoning needs to live somewhere durable and close to the code.

## Decision
I record every significant architecture decision as an Architecture Decision Record in `docs/adr/`, using the lightweight Michael Nygard format (Context, Decision, Consequences). ADRs are numbered in order and stay immutable once Accepted. When a later decision changes an earlier one, I write a new ADR that supersedes it rather than editing the old one.

Each milestone in `ROADMAP.md` lists the decisions to capture. I write the ADR when the decision is made and link it from the roadmap status table.

## Consequences
- The repo carries a visible decision log, which is useful for learning and as a portfolio signal.
- There is a small writing overhead per decision, which I accept deliberately.
- Superseded ADRs stay in history (marked "Superseded by #N") instead of being deleted, so the evolution of the design stays traceable.

## Template
See `template.md` in this folder for the format to copy for each new record.
