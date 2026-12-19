export function truncatePolicyBodies(shop: unknown): unknown {
  if (!shop || typeof shop !== "object") return shop;

  const result = { ...(shop as Record<string, unknown>) };

  for (const field of [
    "shippingPolicy",
    "refundPolicy",
    "privacyPolicy",
    "termsOfService",
  ]) {
    const policy = result[field];
    if (!policy || typeof policy !== "object") continue;

    const policyRecord = policy as Record<string, unknown>;

    if (typeof policyRecord.body === "string") {
      result[field] = {
        ...policyRecord,
        body: policyRecord.body.slice(0, 2000),
      };
    }
  }

  return result;
}