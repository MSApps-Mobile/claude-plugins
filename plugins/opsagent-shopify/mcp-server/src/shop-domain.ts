/**
 * The one shop-domain rule for this server.
 *
 * Every Shopify call builds its URL as `https://${shop}/...` and, for the Admin and
 * Storefront GraphQL APIs, sends an access token in a header. If `shop` were not
 * pinned to a `<handle>.myshopify.com` host, a caller (or a prompt-injected model, or
 * a mistyped SHOPIFY_DEFAULT_SHOP) could send that token to any host. So every client
 * checks the resolved shop with this module BEFORE it builds a URL, and the tool
 * schemas in server.ts use the same pattern.
 *
 * The SDK package (`../../sdk/src/shop-domain.js`) carries the same rule because the
 * two packages are built and shipped separately; `tests/shop-domain.test.ts` fails if
 * the two patterns ever disagree.
 */

/** A bare `<handle>.myshopify.com` host: no scheme, port, path, query, userinfo or trailing dot. */
export const SHOP_DOMAIN_PATTERN = /^[a-z0-9-]+\.myshopify\.com$/i;

export const SHOP_DOMAIN_FORMAT_HINT = "Expected format: <handle>.myshopify.com";

export function isValidShopDomain(shop: unknown): shop is string {
  return typeof shop === "string" && SHOP_DOMAIN_PATTERN.test(shop);
}

/**
 * Throw `makeError(message)` unless `shop` is a valid `<handle>.myshopify.com` host.
 * The message never repeats the rejected value: a misconfigured env var could hold a
 * token, and error text is returned to the model.
 */
export function assertShopDomain(
  shop: unknown,
  makeError: (message: string) => Error
): asserts shop is string {
  if (!isValidShopDomain(shop)) {
    throw makeError(`Invalid shop domain. ${SHOP_DOMAIN_FORMAT_HINT}`);
  }
}
