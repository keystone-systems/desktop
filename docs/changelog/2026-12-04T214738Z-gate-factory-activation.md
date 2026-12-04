# Gate factory activation

Keep agent/release workflows disabled until SOFTWARE_FACTORY_ENABLED is explicitly enabled after credential and protection setup. Preserve legacy triage until that switch. This allows reviewed code to merge without activating an incomplete automation path.

Validation: workflow YAML parsing and shared setup tests; native project checks remain independent.
