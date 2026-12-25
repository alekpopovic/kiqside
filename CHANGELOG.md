# Changelog

## 3.0.0 — unreleased

* Added the storage behaviour, ETS and PostgreSQL backends, workflow outputs, deadlines, cancellation, resume and Saga compensation.
* Added bounded payload validation, optional compression and authenticated encryption, fencing, supervised outbox publishing and isolation of failed deliveries.
* Added worker hooks, typed argument checks, Mix commands, batch reservation and acknowledgement APIs, Sentinel support and operational dashboard controls.
* Changed Redis dependency handling and outbox retention. Stop older consumers and upgrade the outbox schema before enabling new publishers. See OPERATIONS.md.

## 2.0.0

Introduced Redis job references, tenant-specific processing, queue controls, operational history and the optional LiveView dashboard.
