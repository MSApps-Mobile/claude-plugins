import { afterEach, describe, expect, it, vi } from "vitest";
import { ADMIN_QUERIES, getProduct } from "../src/admin";
// @ts-expect-error plain JS module without type declarations
import { createAdminClient } from "../../sdk/src/admin-client.js";

const variantNode = (codes: string[]) => ({
  id: "gid://shopify/ProductVariant/1",
  barcodes: { edges: codes.map((value) => ({ node: { value } })) },
});
const productBody = (codes: string[]) => ({
  data: { product: { id: "gid://shopify/Product/1", variants: { edges: [{ node: variantNode(codes) }] } } },
});
const ok = (body: unknown) =>
  new Response(JSON.stringify(body), { status: 200, headers: { "content-type": "application/json" } });

afterEach(() => vi.unstubAllGlobals());

describe("Admin product queries read barcodes, not the deprecated barcode", () => {
  it("PRODUCT_GET selects barcodes and no bare barcode field", () => {
    expect(ADMIN_QUERIES.PRODUCT_GET).toMatch(/barcodes\(first: 20\)/);
    expect(ADMIN_QUERIES.PRODUCT_GET).not.toMatch(/\bbarcode\b(?!s)/);
  });

  it("mcp-server getProduct maps the first barcode onto barcode", async () => {
    vi.stubGlobal("fetch", vi.fn().mockResolvedValue(ok(productBody(["111", "222"]))));
    const p: any = await getProduct("gid://shopify/Product/1", {
      shop: "demo.myshopify.com",
      adminToken: "t",
    });
    expect(p.variants.edges[0].node.barcode).toBe("111");
    expect(p.variants.edges[0].node.barcodes).toEqual(["111", "222"]);
  });

  it("mcp-server getProduct yields null barcode when the variant has none", async () => {
    vi.stubGlobal("fetch", vi.fn().mockResolvedValue(ok(productBody([]))));
    const p: any = await getProduct("gid://shopify/Product/1", {
      shop: "demo.myshopify.com",
      adminToken: "t",
    });
    expect(p.variants.edges[0].node.barcode).toBeNull();
  });

  it("sdk getProduct sends barcodes and maps the first barcode", async () => {
    const fetchImpl = vi.fn().mockResolvedValue(ok(productBody(["abc", "def"])));
    const client = createAdminClient({ shopDomain: "demo.myshopify.com", accessToken: "t", fetchImpl });
    const p = await client.getProduct("gid://shopify/Product/1");
    expect(JSON.parse(fetchImpl.mock.calls[0][1].body).query).toMatch(/barcodes\(first: 20\)/);
    expect(p.variants.edges[0].node.barcode).toBe("abc");
    expect(p.variants.edges[0].node.barcodes).toEqual(["abc", "def"]);
  });
});
