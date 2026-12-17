# 1. Record architecture decisions

- Date: 2026-12-16
- Status: Accepted

## Context

This repository is built like a company project: other engineers, reviewers and future maintainers need to know why the infrastructure looks the way it does, not only what it contains. Commit messages and pull requests explain individual changes, but the reasons behind larger choices (state backend, NAT layout, CI permissions) get lost over time.

## Decision

Significant decisions are recorded as Architecture Decision Records (ADRs), following the format described by Michael Nygard in "Documenting Architecture Decisions".

- Each ADR is a Markdown file in `docs/adr/`, named `NNNN-short-title.md` with a four-digit sequence number.
- Each ADR has a title, date, status, context, decision, consequences and, when useful, the alternatives that were considered.
- Status is one of: Proposed, Accepted, Superseded by ADR NNNN.
- An accepted ADR is not rewritten. When a decision changes, a new ADR supersedes the old one, and the old one gets its status updated.
- A pull request that makes a significant decision includes its ADR.

## Consequences

- Reviewers and new team members can read the reasoning behind the design without asking.
- Trade-offs, such as accepting a single NAT gateway in `dev`, are written down together with their risks.
- Writing an ADR takes a few minutes per decision. Small, easily reversible choices do not need one.
