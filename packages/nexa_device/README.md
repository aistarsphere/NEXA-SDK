# nexa_device (deprecated)

Compatibility shim of the Star Sphere SDK rename. It re-exports
[`star_sphere_device`](../star_sphere_device) so existing `package:nexa_device/...` imports and
dependencies on `packages/nexa_device` keep working. New code depends on `star_sphere_device`.
See [MIGRATION.md](../../MIGRATION.md).
