/**
 * @opsagents/shopify-sdk — Storefront API client (re-export from opsagent-core).
 *
 * The Storefront MCP adapter already exists in @opsagent/core. This module
 * re-exports it and adds a thin convenience layer so SDK consumers get a
 * consistent API shape between Admin and Storefront clients.
 *
 * For new integrations, prefer createAdminClient from admin-client.js — the
 * Storefront client is for catalog-only read paths where no admin token exists.
 */

// Re-export the existing Storefront MCP client factory and schemas
// from @opsagent/core if available, otherwise provide a standalone version.

import { DEFAULT_SHOPIFY_API_VERSION } from "./api-version.js";

// Card Q0W9KeDW: one constant for the whole SDK — see api-version.js.
const DEFAULT_API_VERSION = DEFAULT_SHOPIFY_API_VERSION;

/**
 * Preserve the previous 2,000-character policy response limit in the client,
 * because ShopPolicy.body does not accept a truncateAt GraphQL argument.
 */
function truncatePolicyBodies(shop, limit = 2000) {
  if (!shop || typeof shop !== "object") return shop;

  const result = { ...shop };
  for (const field of ["shippingPolicy", "refundPolicy", "privacyPolicy", "termsOfService"]) {
    const policy = result[field];
    if (policy && typeof policy === "object" && typeof policy.body === "string") {
      result[field] = { ...policy, body: policy.body.slice(0, limit) };
    }
  }
  return result;
}

/**
 * @typedef {Object} StorefrontClientConfig
 * @property {string} shopDomain
 * @property {string} [storefrontToken] Storefront API access token
 * @property {string} [apiVersion]
 * @property {typeof fetch} [fetchImpl]
 */

/**
 * Create a Shopify Storefront API client.
 *
 * Two transport paths:
 * 1. Storefront MCP (JSON-RPC at /api/mcp) — no token required
 * 2. Storefront GraphQL — requires storefrontToken
 *
 * @param {StorefrontClientConfig} config
 */
export function createStorefrontClient(config) {
  if (!config?.shopDomain) throw new Error("shopify-sdk: shopDomain required");

  const apiVersion = config.apiVersion || DEFAULT_API_VERSION;
  const fetchImpl = config.fetchImpl || globalThis.fetch;
  const mcpUrl = `https://${config.shopDomain}/api/mcp`;
  const gqlUrl = `https://${config.shopDomain}/api/${apiVersion}/graphql.json`;

  /**
   * Call Storefront MCP endpoint (no token).
   */
  async function callMcp(method, params = {}) {
    const id = Math.random().toString(36).slice(2) + Date.now().toString(36);
    const res = await fetchImpl(mcpUrl, {
      method: "POST",
      headers: { "Content-Type": "application/json", Accept: "application/json" },
      body: JSON.stringify({
        jsonrpc: "2.0",
        id,
        method: "tools/call",
        params: { name: method, arguments: params },
      }),
    });
    if (!res.ok) {
      const text = await res.text().catch(() => "");
      throw new Error(`shopify-sdk: Storefront MCP ${res.status}: ${text.slice(0, 300)}`);
    }
    const payload = await res.json();
    if (payload.error) throw new Error(`shopify-sdk: MCP error: ${payload.error.message}`);
    return payload.result;
  }

  /**
   * Call Storefront GraphQL (requires token).
   */
  async function graphql(query, variables = {}) {
    if (!config.storefrontToken) {
      throw new Error("shopify-sdk: Storefront GraphQL requires storefrontToken");
    }
    const res = await fetchImpl(gqlUrl, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-Shopify-Storefront-Access-Token": config.storefrontToken,
      },
      body: JSON.stringify({ query, variables }),
    });
    if (!res.ok) {
      const text = await res.text().catch(() => "");
      throw new Error(`shopify-sdk: Storefront GraphQL ${res.status}: ${text.slice(0, 300)}`);
    }
    const payload = await res.json();
    if (payload.errors?.length) {
      throw new Error(`shopify-sdk: ${payload.errors.map(e => e.message).join("; ")}`);
    }
    return payload.data;
  }

  return {
    shopDomain: config.shopDomain,
    callMcp,
    graphql,

    async searchProducts(query, { limit = 10 } = {}) {
      // Shopify renamed `search_shop_catalog` -> `search_catalog` and nested
      // the args (card N1UJorTX, probed live 2026-08-26 on a live store; the old
      // name answers JSON-RPC -32602 "Tool not found"). Results are UCP-shaped;
      // money amounts are MINOR units (29900 = 299.00 USD).
      return callMcp("search_catalog", { catalog: { query, pagination: { limit } } });
    },

    async getProduct(handle) {
      // Card Q0W9KeDW: `productByHandle` is DEPRECATED — the supported spelling is
      // the top-level `product(handle:)`.
      const data = await graphql(`
        query($handle: String!) {
          product(handle: $handle) {
            id title handle description(truncateAt: 500) vendor productType tags
            availableForSale totalInventory
            priceRange { minVariantPrice { amount currencyCode } maxVariantPrice { amount currencyCode } }
            featuredImage { url altText width height }
            variants(first: 10) { nodes { id title availableForSale quantityAvailable price { amount currencyCode } } }
          }
        }
      `, { handle });
      return data.product;
    },

    async listCollections({ limit = 20 } = {}) {
      const data = await graphql(`
        query($first: Int!) { collections(first: $first) { nodes { id handle title description(truncateAt: 200) } } }
      `, { first: limit });
      return data.collections.nodes;
    },

    async getPolicies() {
      const data = await graphql(`
        query { shop { name shippingPolicy { title body } refundPolicy { title body } privacyPolicy { title body } termsOfService { title body } } }
      `);
      return truncatePolicyBodies(data.shop);
    },

    async getCart(cartId) {
      return callMcp("get_cart", { cart_id: cartId });
    },

    async updateCart(params) {
      return callMcp("update_cart", params);
    },

    async healthCheck() {
      try {
        // Live probe with the CURRENT tool name — this is the self-test that
        // must go loud (healthy:false) the next time Shopify renames a tool,
        // instead of silently probing a name that no longer exists (N1UJorTX).
        await callMcp("search_catalog", { catalog: { query: "test", pagination: { limit: 1 } } });
        return { healthy: true, transport: "mcp" };
      } catch (e) {
        return { healthy: false, error: e.message };
      }
    },
  };
}
