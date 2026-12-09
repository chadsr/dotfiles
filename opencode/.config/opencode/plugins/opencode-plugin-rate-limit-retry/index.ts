import { Plugin } from "@opencode/plugin";
import { msUntilReset } from "./reset";

export default Plugin.define({
  id: "rate-limit-retry",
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
  },
});
