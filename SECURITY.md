# Security Policy

## Supported versions

IconKeep is currently in `0.0.x` development. Security fixes apply to the latest `0.0.x` codebase on the main branch.

| Version | Supported |
| :--- | :--- |
| `0.0.x` | Yes |

## Reporting a vulnerability

Report security vulnerabilities privately through GitHub Security Advisories at <https://github.com/iuhgnauh/iconkeep/security/advisories/new> instead of opening a public issue.

## Response and disclosure

Maintainers aim to acknowledge vulnerability reports within 72 hours, assess impact, prepare a fix, and coordinate disclosure once a patched release is available.

## Scope and privilege boundaries

- Local UNIX domain socket permissions (`0600`) and RPC input validation.
- Top-level `.app` write elevation (`grantTopLevelWriteAccess`) touches only the top-level bundle directory and existing `Icon\r`, never `Contents/_CodeSignature` or SIP-protected paths.
- `deepCompatibility` is opt-in (off by default): internal bundle icon sync fails closed for any signed or ad-hoc signed bundle, and runtime config sync (Ghostty, Kitty) refuses to write through symbolic links.
- IconKeep makes no background network requests; network access occurs only when the user manually clicks **Check for Updates** in the About window (querying GitHub Releases API).
