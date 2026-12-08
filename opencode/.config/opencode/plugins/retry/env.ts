// OpenShell sets these to credential placeholders. A shell that prints one ends the session.
export const PLACEHOLDER_VARS = [
  "MCP_GATEWAY_AUTH_TOKEN",
  "ZAI_CODING_PLAN_API_KEY",
];

// The agent's shells would otherwise inherit opencode's environment, placeholders included.
export function stripPlaceholders(env: Record<string, string | undefined>) {
  for (const name of PLACEHOLDER_VARS) delete env[name];
}
