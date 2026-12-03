import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { storefrontGraphQL, StorefrontError } from "../src/storefront";
import { adminGraphQL, AdminError } from "../src/admin";

const ENV_KEYS = [
  "SHOPIFY_DEFAULT_SHOP",
  "SHOPIFY_ADMIN_TOKEN",
  "SHOPIFY_STOREFRONT_TOKEN",
  "SHOPIFY_API_VERSION",
];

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

describe("storefrontGraphQL shop-domain validation", () => {
  const hostile = [
    "evil.example.com",
    "attacker.com/x.myshopify.com",
    "shop.myshopify.com.evil.com",
    "a b.myshopify.com",
    "http://shop.myshopify.com",
  ];

  it.each(hostile)("rejects %s without any network call", async (shop) => {
    await expect(
      storefrontGraphQL("{ shop { name } }", {}, { shop, storefrontToken: "t" })
    ).rejects.toThrow(StorefrontError);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("rejects when no shop is given and no default is set", async () => {
    await expect(
      storefrontGraphQL("{ shop { name } }", {}, { storefrontToken: "t" })
    ).rejects.toThrow(/No shop configured/);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("shapes the request for a valid shop and returns data", async () => {
    fetchMock.mockResolvedValue(jsonResponse({ data: { shop: { name: "Demo" } } }));
    const data = await storefrontGraphQL(
      "{ shop { name } }",
      { a: 1 },
      { shop: "demo-shop.myshopify.com", storefrontToken: "sf-token" }
    );
    expect(data).toEqual({ shop: { name: "Demo" } });
    const [url, init] = fetchMock.mock.calls[0];
    expect(url).toBe("https://demo-shop.myshopify.com/api/2026-10/graphql.json");
    expect(init.headers["X-Shopify-Storefront-Access-Token"]).toBe("sf-token");
    expect(JSON.parse(init.body)).toEqual({ query: "{ shop { name } }", variables: { a: 1 } });
  });

  it("requires a storefront token", async () => {
    await expect(
      storefrontGraphQL("{ x }", {}, { shop: "demo-shop.myshopify.com" })
    ).rejects.toThrow(/requires a token/);
    expect(fetchMock).not.toHaveBeenCalled();
  });
});

describe("adminGraphQL", () => {
  it("fails fast when the admin token is missing", async () => {
    await expect(
      adminGraphQL("{ shop { name } }", {}, { shop: "demo-shop.myshopify.com" })
    ).rejects.toThrow(AdminError);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("shapes the request and returns data", async () => {
    fetchMock.mockResolvedValue(jsonResponse({ data: { shop: { name: "Demo" } } }));
    const data = await adminGraphQL(
      "{ shop { name } }",
      { v: true },
      { shop: "demo-shop.myshopify.com", adminToken: "adm", apiVersion: "2026-10" }
    );
    expect(data).toEqual({ shop: { name: "Demo" } });
    const [url, init] = fetchMock.mock.calls[0];
    expect(url).toBe("https://demo-shop.myshopify.com/admin/api/2026-10/graphql.json");
    expect(init.method).toBe("POST");
    expect(init.headers["X-Shopify-Access-Token"]).toBe("adm");
  });

  it("surfaces GraphQL errors as AdminError", async () => {
    fetchMock.mockResolvedValue(jsonResponse({ errors: [{ message: "Field boom" }] }));
    await expect(
      adminGraphQL("{ x }", {}, { shop: "demo-shop.myshopify.com", adminToken: "adm" })
    ).rejects.toThrow(/Field boom/);
  });

  it("does not retry a 4xx response", async () => {
    fetchMock.mockResolvedValue(new Response("nope", { status: 401 }));
    await expect(
      adminGraphQL("{ x }", {}, { shop: "demo-shop.myshopify.com", adminToken: "adm" })
    ).rejects.toMatchObject({ statusCode: 401 });
    expect(fetchMock).toHaveBeenCalledTimes(1);
  });
});
