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
export interface Plan { asOf: string; christmasEve: string; plannedAt?: string | null; summary: PlanSummary; days: PlanDay[]; orders: PlanOrder[]; receipts: Receipt[] }
export interface Issue {
  uid: string; status: string; urgency: number; impactedObjectType: string; impactedObjectId: string; description: string; resolutionNote?: string;
}

/** One way a plan decision can end, priced by SCO's issue analysis (an ActionScenario). */
export interface DecisionOption {
  optionNumber: string; optionName: string; description: string; supportingData: string;
  /** Value of Christmas orders off the shelf by Christmas Eve (or still promised after Christmas) after this option. */
  costImpact: number;
  /** Days left to act: to the pack day, or to the day the receipt is needed. */
  timeImpact: number;
  feasibility: number; recommended: boolean;
}
export interface DecisionAnalysis { run: number; status: string; rootCause: string; impact: string; recommendation: string; workflowTask: string; options: DecisionOption[] }
export interface DecisionChange { objectType: string; objectId: string; field: string; before: string; after: string; reason: string }
export interface DecisionAnswer { option: string; optionName: string; by: string; at: string; comment: string; reverted: boolean; changes: DecisionChange[] }
/** GET /decisions: a PLAN- Issue with SCO's latest analysis of it and the answer given. */
export interface PlanDecision extends Issue { severity: number; resolutionType?: string; analysis: DecisionAnalysis | null; decision: DecisionAnswer | null }

/** What a supplier's ship notice moved: the changes in SCO and the orders whose pack or shelf day changed. */
export interface UblMoved {
  summary: string;
  changes: { objectType: string; objectId: string; field: string; before: string; after: string }[];
  orders: { salesOrderId: string; customer: string; packBefore: string; packAfter: string; shelfBefore: string; shelfAfter: string }[];
  packedFrom: { before: Record<string, Record<string, number>>; after: Record<string, Record<string, number>> };
}
/** GET /ubl: an OASIS UBL ship notice (DespatchAdvice) sent to a store (out) or received from a supplier (in). */
export interface UblMessage {
  id: number; direction: "in" | "out"; docType: string; docId: string; partyId: string; party: string; orderId: string; shipmentId: string;
  status: string; note: string; channel: string; moved: UblMoved | null; createdAt: string | null; undoneAt: string | null; canUndo: boolean;
}
