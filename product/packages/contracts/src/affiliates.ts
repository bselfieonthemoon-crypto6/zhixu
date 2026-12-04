export type AffiliateAgent = {
  id: string;
  userId: string;
  code: string;
  email: string | null; phone: string | null;
  name: string;
  rateBps: number | null;
  effectiveRateBps: number;
  customerCount: number;
  payingCustomerCount?: number;
  netPaidFen?: string;
  pendingOrderCount: number;
  grossEarnedFen: string;
  reversedFen: string;
  paidOutFen: string;
  balanceFen: string;
  reservedPayoutFen?: string;
  availablePayoutFen?: string;
  createdAt: string;
};

export type AffiliateCustomer = {id: string; userNumber?: string; netPaidFen?: string; paidOrderCount: number; netCommissionFen: string; email: string | null; phone: string | null; promotionSource?: string | null; createdAt: string};
export type AffiliateEntry = {
  id: string;
  kind: 'earn' | 'refund' | 'payout';
  deltaFen: string;
  orderId: string | null;
  orderKind: 'topup' | 'package' | null;
  customerPhone: string | null;
  customerNumber?: string | null;
  customerEmail: string | null;
  paidAmountFen: string | null;
  rateBps: number | null;
  reference: string | null;
  note: string;
  createdAt: string;
};
export type AffiliatePendingOrder = {id: string; customerNumber?: string; orderKind: 'topup' | 'package'; amountFen: string; rateBps: number; createdAt: string};
export type AffiliatePage<T> = {items: T[]; nextCursor: string | null};
