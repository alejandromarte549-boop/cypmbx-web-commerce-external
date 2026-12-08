/** Contratos de ejemplo para desarrollo web. No representan una API pública real. */
export type Identifier = string;
export type Money = { value: number; currency: string };
export type Page<T> = { items: T[]; nextCursor?: string };
export type Product = { id: Identifier; sku: string; name: string; available: number; reserved: number };
export type Supplier = { id: Identifier; name: string; active: boolean };
export type PurchaseOrder = { id: Identifier; supplierId: Identifier; state: "DRAFT" | "SUBMITTED" | "APPROVED" | "RECEIVED" | "CANCELLED"; total: Money };
export type Opportunity = { id: Identifier; title: string; stage: string; owner: string };
export type Invoice = { id: Identifier; reference: string; state: "ISSUED" | "PAID" | "VOID"; total: Money };
export type PriceOption = { level: string; amount: Money; requiresAuthorization: boolean; versionRef: string };
export type CommandContext = { requestId: Identifier; expectedVersion?: number };

export interface WebCommerceAdapter {
  listProducts(): Promise<Page<Product>>;
  listSuppliers(): Promise<Page<Supplier>>;
  listPurchaseOrders(): Promise<Page<PurchaseOrder>>;
  listOpportunities(): Promise<Page<Opportunity>>;
  listInvoices(): Promise<Page<Invoice>>;
  getAuthorizedPriceOptions(productId: Identifier): Promise<PriceOption[]>;
  submitPurchaseOrder(id: Identifier, context: CommandContext): Promise<void>;
  requestPriceAuthorization(productId: Identifier, level: string, context: CommandContext): Promise<void>;
  issueInvoice(orderId: Identifier, context: CommandContext): Promise<Invoice>;
}
