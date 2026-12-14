export interface PlanSummary {
  christmasOrders: number; asPromised: number; plan: number; withDecisions: number; shipEarly: number; repromise: number;
  misses: number; toChase: number; receiptsChecked: number; transitDays: number; capacity: number;
  stress: { suppliersAtWorst: number; dampLotsLost: number; both: number; dampLots: number; lateBy?: number[]; lateByDamp?: number[]; holdsUpTo?: number };
}
export interface PlanDay { day: string; baskets: number; christmasBaskets: number; capacity: number }
export interface PlanOrder {
  salesOrderId: string; customerId: string; customer: string; baskets: number; orderValue: number; committedDelivery: string;
  wantedByChristmas: boolean; packDay: string; onShelf: string; decidedPackDay?: string; decidedOnShelf?: string;
  outcome: string; repromise: boolean;
}
export interface Receipt {
  receiptId: string; supplier: string; parts: string; expected: string; overdue: boolean; worstSlipDays: number; neededBy: string; ordersAtRisk: number;
}
export interface Plan { asOf: string; christmasEve: string; summary: PlanSummary; days: PlanDay[]; orders: PlanOrder[]; receipts: Receipt[] }
export interface Issue {
  uid: string; status: string; urgency: number; impactedObjectType: string; impactedObjectId: string; description: string; resolutionNote?: string;
}
