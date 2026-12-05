# Agent and validation entry points

Use agent.yml for agent events and Luce issue assignment, and validate.yml for existing native validation. Remove separate issue-triage workflows. The triage job is restricted to newly opened issues and retains the existing loop guards and factory handoff condition. Terminal gains the same Luce assignment path as Services and Desktop.

All three repositories currently have SOFTWARE_FACTORY_ENABLED=false. Consolidating the assignment job preserves triage without enabling the separate software factory or changing credential policy. The event-forwarding dispatch URL follows the renamed agent.yml. Validation workflow names and job IDs stay unchanged so required status checks continue matching. Release and service deployment workflows retain their distinct triggers and OIDC identities.

Validate YAML, event guards, renamed dispatch target, and actual native CI before merging. Live issue assignment is not tested by creating unsolicited issues or waking agents.
