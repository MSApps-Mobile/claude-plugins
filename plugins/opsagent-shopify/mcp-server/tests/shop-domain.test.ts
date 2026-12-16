import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { adminGraphQL, AdminError, getShopInfo } from "../src/admin";
import { callStorefrontMcp, storefrontGraphQL, StorefrontError } from "../src/storefront";
import { SHOP_DOMAIN_PATTERN, isValidShopDomain } from "../src/shop-domain";
import {
  SHOP_DOMAIN_PATTERN as SDK_SHOP_DOMAIN_PATTERN,
  isValidShopDomain as sdkIsValidShopDomain,
} from "../../sdk/src/shop-domain.js";
import { createAdminClient } from "../../sdk/src/admin-client.js";
import { createStorefrontClient } from "../../sdk/src/storefront-client.js";

const ENV_KEYS = [
  "SHOPIFY_DEFAULT_SHOP",
  "SHOPIFY_ADMIN_TOKEN",
  "SHOPIFY_STOREFRONT_TOKEN",
  "SHOPIFY_API_VERSION",
];

// Built at runtime so the secret scan in validate-pr.yml never sees a token-shaped literal.
const ADMIN_FIXTURE = ["fake", "admin", "credential", "for", "tests"].join("-");

/** Hosts that must never receive a token. */
const HOSTILE = [
  "evil.example",
  "x.myshopify.com.evil.example",
  "x.myshopify.com/../",
  "x.myshopify.com@evil.example",
  "evil.example#.myshopify.com",
  "evil.example?.myshopify.com",
  "evil.example/x.myshopify.com",
  "x.myshopify.com:8443",
  "x.myshopify.com.",
  "x.myshopify.com\n",
  " x.myshopify.com",
  "https://x.myshopify.com",
  ".myshopify.com",
  "a b.myshopify.com",
  "x.myshopify.co",
];

const VALID = ["demo-shop.myshopify.com", "Demo-Shop.MyShopify.com", "a1.myshopify.com"];

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });
}

let fetchMock: ReturnType<typeof vi.fn>;

beforeEach(() => {
  for (const k of ENV_KEYS) vi.stubEnv(k, "");
  fetchMock = vi.fn();
  vi.stubGlobal("fetch", fetchMock);
});

afterEach(() => {
  vi.unstubAllEnvs();
  vi.unstubAllGlobals();
});

describe("shared shop-domain rule", () => {
  it.each(HOSTILE)("rejects %j", (shop) => {
    expect(isValidShopDomain(shop)).toBe(false);
  });

  it.each(VALID)("accepts %j", (shop) => {
    expect(isValidShopDomain(shop)).toBe(true);
  });

  it("rejects non-strings", () => {
    for (const v of [undefined, null, 42, {}, ["x.myshopify.com"]]) {
      expect(isValidShopDomain(v)).toBe(false);
    }
  });

  it("the SDK carries the identical pattern (the packages ship separately)", () => {
    expect(SDK_SHOP_DOMAIN_PATTERN.source).toBe(SHOP_DOMAIN_PATTERN.source);
    expect(SDK_SHOP_DOMAIN_PATTERN.flags).toBe(SHOP_DOMAIN_PATTERN.flags);
    for (const shop of [...HOSTILE, ...VALID]) {
      expect(sdkIsValidShopDomain(shop)).toBe(isValidShopDomain(shop));
    }
  });
});

describe("adminGraphQL shop-domain validation", () => {
  it.each(HOSTILE)("rejects shop argument %j before any fetch", async (shop) => {
    const err = await adminGraphQL("{ shop { name } }", {}, { shop, adminToken: ADMIN_FIXTURE }).catch(
      (e: unknown) => e
    );
    expect(err).toBeInstanceOf(AdminError);
    expect((err as Error).message).toMatch(/Invalid shop domain/);
    expect((err as Error).message).not.toContain(ADMIN_FIXTURE);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it.each(HOSTILE)("rejects SHOPIFY_DEFAULT_SHOP=%j before any fetch", async (shop) => {
    vi.stubEnv("SHOPIFY_DEFAULT_SHOP", shop);
    vi.stubEnv("SHOPIFY_ADMIN_TOKEN", ADMIN_FIXTURE);
    const err = await getShopInfo().catch((e: unknown) => e);
    expect(err).toBeInstanceOf(AdminError);
    expect((err as Error).message).toMatch(/Invalid shop domain/);
    expect((err as Error).message).not.toContain(ADMIN_FIXTURE);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("does not echo a rejected value (a misplaced token must not leak into the error)", async () => {
    const err = await adminGraphQL("{ x }", {}, { shop: ADMIN_FIXTURE, adminToken: ADMIN_FIXTURE }).catch(
      (e: unknown) => e
    );
    expect(err).toBeInstanceOf(AdminError);
    expect((err as Error).message).not.toContain(ADMIN_FIXTURE);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("a valid <handle>.myshopify.com shop still reaches Shopify", async () => {
    fetchMock.mockResolvedValue(jsonResponse({ data: { shop: { name: "Demo" } } }));
    const data = await adminGraphQL("{ shop { name } }", {}, {
      shop: "demo-shop.myshopify.com",
      adminToken: ADMIN_FIXTURE,
      apiVersion: "2026-10",
    });
    expect(data).toEqual({ shop: { name: "Demo" } });
    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(fetchMock.mock.calls[0][0]).toBe(
      "https://demo-shop.myshopify.com/admin/api/2026-10/graphql.json"
    );
  });

  it("a valid SHOPIFY_DEFAULT_SHOP still reaches Shopify", async () => {
    vi.stubEnv("SHOPIFY_DEFAULT_SHOP", "demo-shop.myshopify.com");
    vi.stubEnv("SHOPIFY_ADMIN_TOKEN", ADMIN_FIXTURE);
    fetchMock.mockResolvedValue(jsonResponse({ data: { shop: { name: "Demo" } } }));
    await expect(getShopInfo()).resolves.toEqual({ name: "Demo" });
    expect(fetchMock.mock.calls[0][0]).toMatch(/^https:\/\/demo-shop\.myshopify\.com\/admin\/api\//);
  });
});

describe("storefront client uses the same rule", () => {
  it.each(HOSTILE)("storefrontGraphQL rejects %j before any fetch", async (shop) => {
    await expect(
      storefrontGraphQL("{ x }", {}, { shop, storefrontToken: "sf" })
    ).rejects.toThrow(StorefrontError);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it.each(HOSTILE)("callStorefrontMcp rejects %j before any fetch", async (shop) => {
    await expect(callStorefrontMcp("search_catalog", {}, { shop })).rejects.toThrow(
      /Invalid shop domain/
    );
    expect(fetchMock).not.toHaveBeenCalled();
  });
});

describe("SDK clients", () => {
  it.each(HOSTILE)("createAdminClient rejects %j before any fetch", (shopDomain) => {
    const fetchImpl = vi.fn();
    expect(() => createAdminClient({ shopDomain, accessToken: ADMIN_FIXTURE, fetchImpl })).toThrow(
      /invalid shopDomain/
    );
    expect(fetchImpl).not.toHaveBeenCalled();
  });

  it.each(HOSTILE)("createStorefrontClient rejects %j before any fetch", (shopDomain) => {
    const fetchImpl = vi.fn();
    expect(() => createStorefrontClient({ shopDomain, fetchImpl })).toThrow(/invalid shopDomain/);
    expect(fetchImpl).not.toHaveBeenCalled();
  });

  it("createAdminClient error does not echo the token", () => {
    try {
      createAdminClient({ shopDomain: ADMIN_FIXTURE, accessToken: ADMIN_FIXTURE, fetchImpl: vi.fn() });
      throw new Error("expected a throw");
    } catch (e) {
      expect((e as Error).message).toMatch(/invalid shopDomain/);
      expect((e as Error).message).not.toContain(ADMIN_FIXTURE);
    }
  });

  it("a valid shopDomain still works", async () => {
    const fetchImpl = vi.fn().mockResolvedValue(jsonResponse({ data: { shop: { name: "Demo" } } }));
    const client = createAdminClient({
      shopDomain: "demo-shop.myshopify.com",
      accessToken: ADMIN_FIXTURE,
      fetchImpl,
    });
    await expect(client.graphql("{ shop { name } }")).resolves.toEqual({ shop: { name: "Demo" } });
    expect(fetchImpl).toHaveBeenCalledTimes(1);
    expect(fetchImpl.mock.calls[0][0]).toBe(
      "https://demo-shop.myshopify.com/admin/api/2026-10/graphql.json"
    );
    expect(fetchImpl.mock.calls[0][1].headers["X-Shopify-Access-Token"]).toBe(ADMIN_FIXTURE);
    expect(() =>
      createStorefrontClient({ shopDomain: "demo-shop.myshopify.com", fetchImpl })
    ).not.toThrow();
  });
});
