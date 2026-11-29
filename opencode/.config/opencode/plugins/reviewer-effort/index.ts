// Reviewer and research agents inherit the session's model; this raises only their reasoning level.
const effort = { review: "max", "security-review": "max", research: "max" };

export default {
  id: "reviewer-effort",
  setup: async (ctx) => {
    await ctx.session.hook("experimental.model.resolve", async (event) => {
      const variant = effort[event.agent];
      if (!variant) return;
      // 2.4.2 has no ctx.model.get, and every ctx call answers { data }.
      const { data: models } = await ctx.model.list();
      const model = models?.find(
        (m) =>
          m.id === event.model.id && m.providerID === event.model.providerID,
      );
      // Core ignores a variant changed in place; it takes a reassigned model.
      if (model?.variants?.some((v) => v.id === variant))
        event.model = { ...event.model, variant };
    });
  },
};
