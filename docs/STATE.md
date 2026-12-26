# Rebind engineering status

2026-12-27. [Website](../apps/website/README.md#cloudflare-deployment) now uses Cloudflare Vite plugin 2.2.3 and cf 1.4.0. All seven Dependabot alerts were fixed in #7. The migration preserved the Worker name, domain, compatibility settings, server bundle and client assets. Frozen install, audit, 18 unit tests, seven Worker tests, 30 sitemap URLs, Chrome checks in six languages and a deployment dry run passed. Repeat HTTP and browser checks after publication.

2026-12-27. [1.5.0 (72)](releases/1.5.0.md) combines [radial menus, sequences and rule management](tasks/RADIAL-001.md) with [Logitech controls and lighting](tasks/LOGI-001.md). The [Keycap menu bar icon](DESIGN.md) shows whether bindings are running. Schema 55. Export settings before upgrading if you may need to downgrade. See [release verification](tasks/REL-150.md).

The tester confirmed sector highlighting and keyboard lighting, including idle and wake. The installed build was not independently identified. Verify a Sparkle upgrade from 1.4.3 with rules, profiles and Accessibility access preserved.

2026-12-25. [1.4.3 (61)](releases/1.4.3.md) adds timed pause, one-step window layout undo, low battery warnings and [device recovery fixes](tasks/DEVICE-001.md). It uses schema 53.

[Release verification](tasks/REL-143.md) and physical device checks are awaiting_verification. The earlier 1.4.2 to 1.4.3 upgrade remains unverified.

See the [roadmap](PLAN.md) and [capability matrix](CAPABILITIES.md) for other open checks.
