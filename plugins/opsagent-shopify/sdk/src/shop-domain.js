/**
 * @opsagents/shopify-sdk — the one shop-domain rule for this SDK.
 *
 * Both clients build `https://${shopDomain}/...` and send an access token to it, so
 * `shopDomain` must be a bare `<handle>.myshopify.com` host, checked before any URL is
 * built. The MCP server (`../../mcp-server/src/shop-domain.ts`) carries the same rule
 * because the two packages are built and shipped separately; the MCP server's
 * `tests/shop-domain.test.ts` fails if the two patterns ever disagree.
 */

/** A bare `<handle>.myshopify.com` host: no scheme, port, path, query, userinfo or trailing dot. */
export const SHOP_DOMAIN_PATTERN = /^[a-z0-9-]+\.myshopify\.com$/i;

/**
 * @param {unknown} shopDomain
 * @returns {boolean}
 */
export function isValidShopDomain(shopDomain) {
  return typeof shopDomain === "string" && SHOP_DOMAIN_PATTERN.test(shopDomain);
}

/**
 * Throw unless `shopDomain` is a valid `<handle>.myshopify.com` host. The message never
 * repeats the rejected value: a misconfigured value could hold a token.
 *
 * @param {unknown} shopDomain
 */
export function assertShopDomain(shopDomain) {
  if (!isValidShopDomain(shopDomain)) {
    throw new Error("shopify-sdk: invalid shopDomain. Expected format: <handle>.myshopify.com");
  }
}
