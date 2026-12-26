# Reporting and deployment

Send sensitive findings privately to the owner of this repository. Use GitHub private vulnerability reporting if enabled. If private contact is unavailable, open a public issue requesting a contact channel without disclosing details. Include affected versions, impact and a sanitized reproduction in the private report.

Restrict storage credentials and dashboard access. Allow only registered workers with `require_workers: true` and an explicit `workers` list. Avoid personal data in queue names, tags, exceptions and metadata. Protect snapshots, dead letters, outbox tables and logs. See OPERATIONS.md for encryption, TLS, retention and migration caveats.

The Compose development credentials are public. Keep the local project on
loopback. Use the separate production configuration with unique secrets,
TLS and restricted access to metrics. Treat signal submission, workflow
approval and the editor worker list as privileged operations. Limit alert
destinations to trusted endpoints and keep webhook URLs out of logs.
