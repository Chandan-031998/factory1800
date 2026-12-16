type FieldKind = 'date' | 'status' | 'money' | 'percent'
export type OperationalColumn = readonly [key: string, label: string, kind?: FieldKind]

export const operations = {
  products: {
    title: 'Vendor Products', detail: 'products',
    columns: [['name','Product'],['sku','SKU'],['brand','Brand'],['category','Category'],['vendor_price','Supply price'],
      ['suggested_price','Suggested price'],['marketplace_price','Final price','money'],['available_quantity','Stock'],['status','Approval','status'],['submitted_at','Submitted','date']],
  },
  inventory: {
    title: 'Vendor Inventory', detail: 'products',
    columns: [['name','Product'],['sku','SKU'],['category','Category'],['available_quantity','Available'],
      ['low_stock_threshold','Low-stock threshold'],['status','Stock status','status'],['updated_at','Last updated','date']],
  },
  orders: {
    title: 'Vendor Orders', detail: 'orders',
    columns: [['order_number','Vendor order'],['source_order_reference','Source order'],['payment_status','Payment','status'],
      ['status','Fulfilment','status'],['vendor_earnings','Earnings','money'],['created_at','Ordered','date']],
  },
  'custom-requests': {
    title: 'Custom Requests',
    columns: [['id','Request ID'],['source_request_reference','Customer reference'],['category','Category'],['quantity','Quantity'],
      ['expected_delivery_date','Expected delivery','date'],['status','Status','status'],['created_at','Created','date']],
  },
  quotations: {
    title: 'Quotations',
    columns: [['id','Quotation ID'],['custom_request_id','Request ID'],['proposed_customer_price','Proposed price','money'],
      ['estimated_delivery_days','Delivery days'],['valid_until','Valid until','date'],['status','Status','status']],
  },
  shipping: {
    title: 'Shipping & Logistics',
    columns: [['order_number','Vendor order'],['source_order_reference','Source order'],['fulfilment_type','Fulfilment'],
      ['provider_code','Carrier'],['awb_number','Tracking number'],['dispatch_at','Dispatched','date'],
      ['expected_delivery_at','Expected delivery','date'],['status','Status','status']],
  },
  returns: {
    title: 'Returns & Disputes',
    columns: [['id','Case ID'],['vendor_order_item_id','Vendor order item'],['reason','Reason'],
      ['recommendation','Recommendation'],['status','Status','status'],['created_at','Requested','date']],
  },
  commissions: {
    title: 'Commission Management',
    columns: [['scope','Scope'],['category','Category'],['product','Product'],['calculation_type','Model'],
      ['percentage_rate','Rate'],['fixed_amount','Fixed amount'],['effective_from','Effective from','date'],
      ['effective_to','Effective to','date'],['version','Version'],['is_active','Active']],
  },
  'vendor-invoices': {
    title:'Vendor Invoices', detail:'orders',
    columns:[['order_number','Vendor order'],['vendor_invoice_number','Invoice number'],['vendor_invoice_received_at','Received','date'],
      ['vendor_earnings','Agreed supply amount','money']],
  },
  transactions: {
    title:'Vendor Transactions',
    columns:[['transaction_type','Type'],['amount','Amount','money'],['source_reference','Reference'],['occurred_at','Recorded','date']],
  },
  settlements: {
    title: 'Payments & Settlements',
    columns: [['id','Settlement ID'],['cycle_start','Period start','date'],['cycle_end','Period end','date'],
      ['gross_amount','Gross','money'],['deductions_amount','Deductions','money'],['payable_amount','Payable','money'],
      ['status','Status','status'],['processed_at','Processed','date']],
  },
  promotions: {
    title: 'Vendor Promotions',
    columns: [['id','Request ID'],['product','Product'],['request_type','Promotion type'],
      ['status','Status','status'],['submitted_at','Submitted','date']],
  },
  support: {
    title: 'Vendor Support', detail: 'support',
    columns: [['id','Ticket ID'],['subject','Subject'],['category','Category'],['priority','Priority'],
      ['status','Status','status'],['created_at','Created','date'],['updated_at','Last updated','date']],
  },
} as const satisfies Record<string, { title: string; detail?: string; columns: readonly OperationalColumn[] }>

export type OperationalResource = keyof typeof operations
