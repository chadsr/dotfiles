import { Plugin } from "@opencode/plugin";
import { stripPlaceholders } from "./env.ts";
import { msUntilReset } from "./reset.ts";

export default Plugin.define({
  id: "retry",
  async setup(ctx) {
    await ctx.session.hook("retry", (event) => {
      const delay = msUntilReset(
        event.error.message,
        event.model.providerID,
        Date.now(),
        event.error,
      );
      if (delay !== undefined) event.decision = { delay, retry: true };
    });
    await ctx.shell.hook("create.before", (event) => {
      stripPlaceholders(event.env);
    });
  },
});
