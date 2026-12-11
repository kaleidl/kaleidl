# Security policy

## Supported versions

| Version | Supported |
| --- | --- |
| 0.1.8 (final release of this line) | no new releases; fixes land in the core |
| anything older | no |

The engine lives on in [kaleidl-rs](https://github.com/kaleidl/kaleidl-rs)
and its runtimes; a report here is fixed there.

## Reporting a vulnerability

Report it privately through GitHub private vulnerability reporting: open a
security advisory at
https://github.com/kaleidl/kaleidl/security/advisories/new — not a public
issue. The report travels with the fix into the core.

## Scope

Kaleidl is a labeling engine: it reads a profile (LML or YAML) and a
document tree and computes label strings. It opens no ports and makes no
outbound requests, so there is no network surface; the surface is the code
that parses profile and document files.

In scope: a crafted profile or document that crashes, hangs or exhausts
memory in this gem's LML parser, profile loader or engine. Out of scope: a
host that passes untrusted input somewhere else, or anything needing access
to the machine the gem runs on.
