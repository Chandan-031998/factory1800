// Checked-in Phase 1 database types. Regenerate after every applied migration with:
// supabase gen types typescript --linked > src/types/database.types.ts
export type Json = string | number | boolean | null | { [key: string]: Json | undefined } | Json[]

type Table<Row extends Record<string, unknown>, Insert extends Record<string, unknown> = Partial<Row>, Update extends Record<string, unknown> = Partial<Insert>> = {
  Row: Row
  Insert: Insert
  Update: Update
  Relationships: []
}

type Timestamped = { created_at: string; updated_at: string }
type LooseRow = { id: string; [key: string]: Json | undefined }

export type Database = {
  public: {
    Tables: {
      customisation_categories: Table<LooseRow>
      customisation_settings: Table<LooseRow>
      product_customisation_settings: Table<LooseRow>
      customisation_requests: Table<{
        id: string; customer_id: string; reference: string | null; status: string;
        draft: Json; submitted_at: string | null
      } & Timestamped>

      profiles: Table<{ id: string; full_name: string | null; phone: string | null; avatar_path: string | null; marketing_consent: boolean } & Timestamped,
        { id: string; full_name?: string | null; phone?: string | null; avatar_path?: string | null; marketing_consent?: boolean }>
      roles: Table<LooseRow>
      permissions: Table<LooseRow>
      user_roles: Table<{ user_id: string; role_id: string; assigned_by: string | null; created_at: string }>
      role_permissions: Table<{ role_id: string; permission_id: string; created_at: string }>
      addresses: Table<{ id: string; user_id: string; label: string; recipient_name: string; phone: string | null; line1: string; line2: string | null; city: string; state: string; postal_code: string; country_code: string; is_default: boolean } & Timestamped,
        { id?: string; user_id: string; label?: string; recipient_name: string; phone?: string | null; line1: string; line2?: string | null; city: string; state: string; postal_code: string; country_code?: string; is_default?: boolean }>
      categories: Table<{ id: string; parent_id: string | null; name: string; slug: string; description: string | null; image_path: string | null; sort_order: number; is_active: boolean; vendor_required_documents?: string[]; vendor_expiring_documents?: string[] } & Timestamped>
      fabrics: Table<LooseRow>
      occasions: Table<LooseRow>
      colours: Table<LooseRow>
      sizes: Table<LooseRow>
      collections: Table<LooseRow>
      products: Table<{ id: string; external_id: string | null; category_id: string; fabric_id: string | null; occasion_id: string | null; primary_colour_id: string | null; name: string; slug: string; description: string; care_instructions: string | null; status: Database['public']['Enums']['product_status']; is_featured: boolean; is_new: boolean; is_bestseller: boolean; seo_title: string | null; seo_description: string | null; metadata: Json; published_at: string | null; archived_at: string | null } & Timestamped>
      product_variants: Table<{ id: string; product_id: string; colour_id: string | null; size_id: string | null; sku: string; barcode: string | null; title: string | null; selling_price_paise: number; original_price_paise: number | null; weight_grams: number | null; attributes: Json; is_active: boolean } & Timestamped>
      product_images: Table<{ id: string; product_id: string; variant_id: string | null; storage_path: string; alt_text: string; sort_order: number; is_primary: boolean; created_at: string }>
      product_attributes: Table<LooseRow>
      product_attribute_values: Table<LooseRow>
      collection_products: Table<{ collection_id: string; product_id: string; sort_order: number; created_at: string }>
      catalog_order_expenses: Table<{order_id:string;basis:'estimated'|'actual';shipping_paise:number;marketing_paise:number;
        packaging_paise:number;processing_paise:number;internal_supply_paise:number;other_paise:number;updated_at:string;updated_by:string|null}>
      inventory: Table<{ variant_id: string; quantity_on_hand: number; quantity_reserved: number; reorder_level: number; updated_at: string }>
      inventory_transactions: Table<LooseRow>
      carts: Table<{ id: string; user_id: string; status: string; currency: string; applied_coupon_code: string | null; applied_bundle_id: string | null } & Timestamped,
        { id?: string; user_id: string; status?: string; currency?: string; applied_coupon_code?: string | null; applied_bundle_id?: string | null }>
      cart_items: Table<{ id: string; cart_id: string; variant_id: string; quantity: number } & Timestamped,
        { id?: string; cart_id: string; variant_id: string; quantity: number }>
      wishlists: Table<{ id: string; user_id: string; name: string } & Timestamped,
        { id?: string; user_id: string; name?: string }>
      wishlist_items: Table<{ wishlist_id: string; product_id: string; created_at: string }, { wishlist_id: string; product_id: string }>
      recently_viewed: Table<{ user_id: string; product_id: string; viewed_at: string }, { user_id: string; product_id: string; viewed_at?: string }>
      matching_products: Table<{ product_id: string; matching_product_id: string; sort_order: number; created_at: string }>
      product_bundles: Table<LooseRow>
      bundle_items: Table<LooseRow>
      orders: Table<{ id: string; user_id: string; order_number: string; idempotency_key: string; status: Database['public']['Enums']['order_status']; payment_status: Database['public']['Enums']['payment_status']; fulfilment_status: Database['public']['Enums']['fulfilment_status']; payment_method: 'cod' | 'razorpay' | 'cashfree'; delivery_method: string; expires_at: string | null; inventory_released_at: string | null; inventory_committed_at: string | null; currency: string; subtotal_paise: number; discount_paise: number; shipping_paise: number; tax_paise: number; total_paise: number; email: string | null; phone: string | null; shipping_address: Json; billing_address: Json | null; coupon_code: string | null; checkout_intent: Json | null; notes: string | null; placed_at: string } & Timestamped>
      order_items: Table<LooseRow>
      order_status_history: Table<LooseRow>
      payments: Table<LooseRow>
      payment_events: Table<LooseRow>
      shipments: Table<{ id:string;order_id:string;provider:string|null;tracking_number:string|null;tracking_url:string|null;estimated_delivery_date:string|null;status:Database['public']['Enums']['fulfilment_status'];shipped_at:string|null;delivered_at:string|null;metadata:Json } & Timestamped>
      invoices: Table<LooseRow>
      return_requests: Table<LooseRow>
      refunds: Table<LooseRow>
      coupons: Table<LooseRow>
      coupon_usage: Table<LooseRow>
      promotions: Table<LooseRow>
      newsletter_subscribers: Table<LooseRow>
      product_reviews: Table<LooseRow>
      banners: Table<{ id:string;name:string;image_path:string;mobile_image_path:string|null;heading:string|null;body:string|null;link_label:string|null;link_url:string|null;placement:string;sort_order:number;is_published:boolean;starts_at:string|null;ends_at:string|null } & Timestamped>
      homepage_sections: Table<{ id:string;section_key:string;section_type:string;heading:string|null;content:Json;sort_order:number;is_published:boolean } & Timestamped>
      navigation_menus: Table<{ id:string;menu_key:string;label:string;url:string;parent_id:string|null;sort_order:number;is_published:boolean;metadata:Json } & Timestamped>
      grievance_complaints: Table<{
        id: string; reference: string; name: string; email: string; mobile: string; order_reference: string | null
        category: string; description: string; attachments: Json; status: string; created_at: string
        acknowledgement_due: string; resolution_due: string; acknowledged_at: string | null; resolved_at: string | null
      }>
      grievance_history: Table<{
        id: number; complaint_id: string; actor_id: string | null; status: string; note: string; created_at: string
      }>
      website_settings: Table<{ key: string; value: Json; is_public: boolean; description: string | null; updated_by: string | null } & Timestamped>
      shipping_methods: Table<{id:string;code:string;name:string;description:string|null;charge_paise:number;free_threshold_paise:number|null;estimated_days_min:number|null;estimated_days_max:number|null;is_active:boolean;sort_order:number;logistics_default:boolean}&Timestamped>
      content_pages: Table<LooseRow>
      faqs: Table<LooseRow>
      contact_messages: Table<LooseRow>
      notifications: Table<LooseRow>
      support_tickets: Table<LooseRow>
      audit_logs: Table<{ id: number; actor_id: string | null; action: string; table_name: string; record_id: string | null; old_data: Json | null; new_data: Json | null; request_id: string | null; ip_hash: string | null; created_at: string }>
    }
    Views: Record<never, never>
    Functions: {
      core_lp4_admin_performance: { Args: {from_day?:string;to_day?:string;partner?:string}; Returns:Json }
      core_lp3_admin_cases: { Args: {kind:string;target?:string;page?:number;status?:string}; Returns:Json }
      core_lp3_action: { Args: {target:string;kind:string;operation:string;action:string;version:number;details?:Json}; Returns:Json }
      core_lp2_admin_history: { Args: { target:string }; Returns:Json }
      core_logistics_portal_review: { Args: { action?:string;target?:string;details?:Json }; Returns:Json }
      core_logistics_portal_rollout: { Args: { target?:string;desired?:boolean }; Returns:Json }
      core_hd1_admin: { Args: { action?:string;details?:Json }; Returns:Json }
      core_hd2_admin: { Args: { action?:string;details?:Json }; Returns:Json }
      core_hd2_checkout_offer: { Args: {coupon:string|null;method:string;bundle:string|null;destination:Json}; Returns:Json }
      core_hd2_product_estimate: { Args: {variant:string;quantity:number;pin:string}; Returns:Json }

      core_logistics_partner_document: { Args: {target:string;change?:Json}; Returns:Json }
      core_logistics_add_method: { Args: {method:string}; Returns:undefined }
      core_logistics_preferences_admin: { Args: {change?:Json}; Returns:Json }
      core_logistics_reverse_admin: { Args: {target:string;change?:Json}; Returns:Json }
      core_logistics_rate_admin: { Args: {change?:Json}; Returns:Json }
      core_logistics_quote: { Args: {coupon:string|null;method:string;bundle:string|null;destination:Json}; Returns:Json }
      core_logistics_config: { Args: {action?:string;details?:Json}; Returns:Json }
      core_logistics_shipment: { Args: {target:string;action?:string;details?:Json}; Returns:Json }
      core_hd5_admin: {Args:{action?:string;details?:Json};Returns:Json}
      core_hd5_collection: {Args:{target:string;operation_id:string;action:string;details?:Json};Returns:Json}
      core_logistics_finance: { Args: {action?:string;details?:Json}; Returns:Json }
      core_logistics_read: { Args: { queue?: string; page?: number; search?: string; city?: string;
        partner?: string; milestone?: string; from_day?: string; to_day?: string; assignment?:string }; Returns: Json }

      core_delivery_partner_admin:{Args:{change?:Json;search?:string;status?:string;page?:number};Returns:Json}
      core_historical_delivery_holds:{Args:Record<string,never>;Returns:Json}
      core_delivery_checkout:{Args:{method:string;city:string;region:string;pin:string;payment:string};Returns:boolean}
      core_storefront_cod_enabled:{Args:Record<string,never>;Returns:boolean}
      core_delivery_partners_for_order:{Args:{target:string};Returns:Json}
      core_delivery_return_options:{Args:{target:string};Returns:Json}
      core_schedule_local_return:{Args:{target:string;partner:string;reference?:string;pickup_at?:string};Returns:undefined}
      core_inspect_returned_parcel:{Args:{target:string;item:string;inspection:Json};Returns:undefined}
      admin_cashfree_payments: {Args:{filter?:string;page?:number};Returns:Json}
      admin_storefront_inventory: {Args:{p_page:number;p_search?:string;p_filter?:string};Returns:Json}
      admin_storefront_orders: {Args:{p_page:number;p_search?:string;p_stage?:string};Returns:Json}
      admin_storefront_customers: {Args:{p_page:number;p_search?:string};Returns:Json}
      admin_storefront_customer: {Args:{target:string};Returns:Json}
      save_catalogue_group_items: {Args:{kind:string;target:string;items:Json};Returns:undefined}
      manage_my_address: {Args:{operation:string;target?:string|null;details?:Json};Returns:Database['public']['Tables']['addresses']['Row']}
      core_hd4_customer_parcels: {Args:{target:string};Returns:Json}
      core_hd4_issue: {Args:{target:string;parcel:string};Returns:Json}
      my_storefront_order_detail: {Args:{target:string};Returns:Json}
      save_catalogue_product: {Args:{target:string;body:Json};Returns:string}
      duplicate_catalogue_product: {Args:{source:string};Returns:string}
      set_catalogue_product_status: {Args:{targets:string[];next_status:Database['public']['Enums']['product_status']};Returns:undefined}
      manage_catalogue_image: {Args:{target:string;image:string;replacement?:string|null};Returns:undefined}
      set_catalogue_primary_image: {Args:{target:string;image:string};Returns:undefined}
      save_storefront_seo: { Args: { payload: Json; expected_updated_at: string }; Returns: undefined }
      vendor_invoice_gstin: { Args: { target: string; registered_gstin?: string }; Returns: string | null }
      storefront_order_sellers: { Args: { target: string }; Returns: Json }
      catalog_listing_disclosures: { Args: { product_ids: string[] }; Returns: Json }
      can_manage_grievances: { Args: Record<string, never>; Returns: boolean }
      can_manage_business: { Args: Record<string, never>; Returns: boolean }
      save_business_setting: { Args: { setting_key: string; payload: Json; expected_updated_at: string }; Returns: undefined }
      business_policy_admin: { Args: { page_slug: string; payload?: Json }; Returns: Json }
      grievance_update: { Args: { target: string; next_status: string; note: string; expected_status: string }; Returns: undefined }
      studio_vendor_accounts: { Args: Record<string, never>; Returns: Json }
      studio_vendor_portal: { Args: { target: string }; Returns: Json }
      studio_manufacturing_admin: { Args: { target?: string }; Returns: Json }
      studio_order_billing: { Args: {target:string;address:Json}; Returns: undefined }
      studio_send_specification: { Args: {target:string;design:string}; Returns: undefined }
      studio_commerce_detail: { Args: { target:string }; Returns: Json }
      studio_customer_metrics: { Args: Record<string,never>; Returns: Json }
      studio_public_commerce_settings: { Args: Record<string,never>; Returns: Json }
      studio_order_reference_lookup: { Args: { reference:string }; Returns: string|null }
      studio_record_payment: { Args: { target:string;operation:string;amount:number;reference:string;original?:string;remark?:string }; Returns: string }
      studio_order_service: { Args: { target:string;operation:string;body:string;service_id?:string }; Returns: string }
      studio_record_cost: { Args: { target:string;component:string;amount:number;reference:string;explanation:string }; Returns: string }
      studio_vendor_outstanding: { Args: { page_number: number }; Returns: Json }
      studio_financial_report: { Args: { first_day:string;last_day:string;report_group:string }; Returns: Json }
      studio_commerce_settings: { Args: { payload?:Json }; Returns: Json }
      studio_settlement_extras: { Args: { target:string }; Returns: Json }
      studio_settlement_adjust: { Args: { payment:string;amount:number;reference:string;reason:string }; Returns: string }
      studio_settlement_proof: { Args: { payment:string }; Returns: string }
      studio_customer_shipping: { Args: { target: string }; Returns: Json }
      studio_capability_save: { Args: { target: string; payload: Json }; Returns: undefined }
      studio_capability_review: { Args: { target: string; approved: boolean; note: string }; Returns: undefined }
      studio_production_template_save: { Args: { target: string; plan: string[]; inspect: boolean }; Returns: undefined }
      studio_assignment_action: { Args: { target: string; operation: string; payload: Json }; Returns: Json }
      studio_production_action: { Args: { target: string; operation: string; payload: Json }; Returns: Json }
      studio_manufacturing_file_reserve: { Args: { parent: string; target: string; payload: Json }; Returns: Json }
      studio_manufacturing_file_remove: { Args: { target: string }; Returns: undefined }
      customisation_workflow_detail: { Args: { target: string }; Returns: Json }
      customisation_workflow_action: { Args: { target: string; operation: string; payload: Json }; Returns: Json }
      customisation_admin_overview: { Args: Record<string, never>; Returns: Json }
      customisation_admin_requests: { Args: { filters: Json }; Returns: Json }
      customisation_admin_form: { Args: { target: string }; Returns: Json }
      customisation_admin_save_form: { Args: { target: string; fields: Json; publish: boolean }; Returns: undefined }
      customisation_catalogue_options: { Args: { category: string; page_number: number }; Returns: Json }
      customisation_configuration: { Args: { product?: string }; Returns: Json }
      customisation_save_draft: { Args: { target: string; payload: Json }; Returns: Json }
      customisation_submit: { Args: { target: string; revision: string }; Returns: Json }
      customisation_update_status: { Args: { target: string; next_status: string }; Returns: undefined }
      customisation_reserve_attachment: { Args: { target: string; attachment: string; field: string | null; filename: string; mime: string; bytes: number }; Returns: Json }
      customisation_remove_attachment: { Args: { target: string; attachment: string }; Returns: undefined }

      admin_catalog_vendor_choices: {Args:{product_ids:string[];search?:string};Returns:{id:string;store_name:string}[]}
      admin_catalog_assignment_vendors: {Args:Record<never,never>;Returns:{id:string;store_name:string}[]}
      commercial_quote_list: {Args:{side:string;supplier?:string|null;tab?:string;search?:string;from_date?:string|null;to_date?:string|null;page_number?:number};Returns:Json}
      commercial_quote_detail: {Args:{target:string;side:string;supplier?:string};Returns:Json}
      commercial_quote_products: {Args:{supplier:string;side:string;search?:string};Returns:Json}
      commercial_quote_command: {Args:{target:string|null;supplier:string;side:string;action:string;expected_revision:number;expected_version:string|null;request_id:string;body:Json};Returns:Json}
      commercial_quote_review_context: {Args:{target:string;line_id:string};Returns:Json}
      admin_catalogue_source_options: {Args:{submission:string};Returns:Json}
      admin_catalogue_sources: {Args:{product?:string;submission?:string};Returns:Json}
      admin_link_catalogue_source: {Args:{product:string;submission:string;approved_event:string;selected_media:string[];expected_source:string|null;reason?:string};Returns:string}
      adjust_assigned_catalogue_stock: {Args:{assignment:string;variant:string;delta:number;expected_available:number;reason:string;request_id:string};Returns:Json}
      vendor_catalogue_assignments: {Args:{supplier:string;page_number?:number};Returns:Json}
      vendor_catalogue_assignment: {Args:{assignment:string};Returns:Json}
      vendor_submission_inventory: {Args:{supplier:string;page_number?:number;search?:string};Returns:Json}
      vendor_dataset_thumbnail_locations: {Args:{supplier:string;media_ids:string[]};Returns:Json}
      admin_catalog_assignment_state: {Args:{product_ids:string[]};Returns:Json}
      admin_catalog_assignment_filter: {Args:{mode:string;supplier:string|null;search:string;publication:string;page_number:number};Returns:Json}
      admin_save_catalog_assignments: {Args:{supplier:string;assignments:Json};Returns:undefined}
      admin_end_catalog_assignment: {Args:{assignment:string;reason:string};Returns:undefined}
      admin_catalog_order_allocations: {Args:{parent:string};Returns:Json}
      admin_catalog_vendor_pickup: {Args:{target:string};Returns:Json}
      admin_catalog_vendor_logistics: {Args:{target:string;operation:string;payload:Json};Returns:undefined}
      catalog_vendor_status_change: {Args:{target:string;next_status:string;note?:string};Returns:undefined}
      my_catalog_order_shipments: {Args:{target:string};Returns:Json}
      catalog_vendor_manages_stock: {Args:{variant:string};Returns:boolean}
      admin_record_catalog_cod_collection: {Args:{target:string;receipt:string};Returns:undefined}
      admin_build_catalog_vendor_settlement: {Args:{supplier:string;period_start:string;period_end:string};Returns:string}
      admin_catalog_vendor_settlement_state: {Args:{target:string;next_status:string;reference?:string};Returns:undefined}
      admin_catalog_settlement_statement: {Args:{target:string};Returns:Json}
      admin_catalog_operations_summary: {Args:Record<never,never>;Returns:Json}
      admin_cancel_catalog_order_line: {Args:{target:string;reason:string};Returns:undefined}
      admin_catalog_return_cases: {Args:{target:string};Returns:Json}
      admin_record_catalog_refund: {Args:{target:string;amount_paise:number;refund_reference:string};Returns:undefined}
      admin_reassign_catalog_order_line: {Args:{target:string;reason:string};Returns:string}
      catalog_vendor_order_message: {Args:{target:string;event:string;note?:string};Returns:undefined}
      admin_save_catalog_order_expenses: {Args:{target:string;cost_basis:string;amounts:Json};Returns:undefined}
      admin_catalog_contribution: {Args:{period_start:string;period_end:string;cost_basis:string};Returns:Json}
      admin_add_catalog_settlement_adjustment: {Args:{target:string;adjustment_type:string;signed_paise:number;reason:string;request_id:string};Returns:undefined}
      admin_review_catalog_supply_price: {Args:{assignment:string;proposal:number;approved:boolean};Returns:undefined}
      admin_record_catalog_vendor_invoice: {Args:{target:string;invoice_number:string;attachment:string;correction_reason?:string};Returns:undefined}
      admin_dispatch_consolidated_catalog_order: {Args:{parent:string;fulfilments:string[];payload:Json};Returns:undefined}
      admin_studio_configured_price: {Args:{target:string};Returns:Json}
      admin_send_studio_configured_price: {Args:{target:string;expected_unit_price_paise:number};Returns:string}
      admin_select_studio_agreed_supplier: {Args:{target:string;assignment:string;agreed_supply_paise:number;production_days:number;agreement:string};Returns:undefined}
      admin_catalog_return_pickup: {Args:{target:string;operation:string;carrier?:string;tracking_reference?:string;pickup_at?:string};Returns:undefined}
      archive_product: { Args: { target_product_id: string }; Returns: undefined }
      create_order: { Args: { shipping_address: Json; idempotency_key: string; coupon_code?: string | null; billing_address?:Json|null;p_delivery_method?:string;p_payment_method?:string;p_bundle_id?:string|null;p_checkout_terms?:Json;p_shipping_address_id?:string|null }; Returns: string }
      calculate_cart: { Args: {p_coupon_code?:string|null;p_delivery_method?:string;p_bundle_id?:string|null}; Returns: Json }
      cancel_my_order: {Args:{p_order_id:string};Returns:undefined}
      my_core_order_progress: {Args:{targets:string[]};Returns:Json}
      core_fulfilment_state: {Args:{target:string};Returns:Json}
      core_fulfilment_stages: {Args:{targets:string[]};Returns:Json}
      core_fulfilment_operation: {Args:{target:string;operation:string;action_name:string;payload:Json};Returns:Json}
      core_shipping_settings: {Args:{p_change?:Json};Returns:Json}
      core_return_options: {Args:{target:string};Returns:Json}
      core_request_item_return: {Args:{target:string;reason:string;details:string|null;attachments:string[];items:Json};Returns:Database['public']['Tables']['return_requests']['Row']}
      core_return_case: {Args:{target:string};Returns:Json}
      core_return_disposition: {Args:{target:string;item:string;operation:string;decision:string;note:string};Returns:undefined}
      track_my_order: {Args:{p_order_number:string};Returns:Json}
      request_return: {Args:{p_order_id:string;p_type:string;p_reason:string;p_details?:string|null;p_attachments?:string[]};Returns:Database['public']['Tables']['return_requests']['Row']}
      review_return: {Args:{p_return_id:string;p_status:string;p_note?:string|null};Returns:Database['public']['Tables']['return_requests']['Row']}
      upsert_shipment: {Args:{p_order_id:string;p_courier:string;p_tracking_number:string;p_tracking_url:string;p_estimated:string;p_status:Database['public']['Enums']['fulfilment_status']};Returns:Database['public']['Tables']['shipments']['Row']}
      has_permission: { Args: { requested_permission: string }; Returns: boolean }
      is_administrator: { Args: Record<never, never>; Returns: boolean }
      vendor_inbox_preferences: { Args: { target: string; low_stock?: boolean; reminders?: boolean }; Returns: Json }
      vendor_notification_inbox: { Args: { target: string; page_number?: number }; Returns: Json }
      vendor_mark_notifications_read: { Args: { target: string; notification_id?: string }; Returns: number }
      studio_vendor_notification_inbox: { Args: { target: string; page_number?: number }; Returns: Json }
      mark_inbox_read: { Args: { scope?: string; target?: string; notification_id?: string }; Returns: number }
      vendor_profile_change_inbox: { Args: { target: string; side: string; page_number?: number; change_id?: string }; Returns: Json }
      vendor_submit_profile_change: { Args: { target: string; request_id: string; changes: Json }; Returns: Json }
      admin_review_vendor_profile_change: { Args: { target: string; change_id: string; approve: boolean; note: string }; Returns: Json }
      vendor_performance_report: { Args: { target: string; start_day: string; end_day: string; page_number?: number }; Returns: Json }
      vendor_published_review_ratings: { Args: { target: string; page_number?: number }; Returns: Json }
      mark_notification_read: { Args: { notification_id: string }; Returns: undefined }
      get_my_roles: { Args: Record<never, never>; Returns: string[] }
      get_my_permissions: { Args: Record<never, never>; Returns: string[] }
      core_can_manage_orders: { Args: { require_mfa?: boolean }; Returns: boolean }
      admin_dashboard: { Args: { p_from?: string; p_to?: string }; Returns: Json }
      admin_vendor_queue_count: { Args: Record<never, never>; Returns: number }
      admin_vendor_dashboard: { Args: { start_day: string; end_day: string }; Returns: Json }
      vendor_dashboard_summary: { Args: { target: string; start_day: string; end_day: string }; Returns: Json }
      admin_vendor_overview: { Args: { from_date: string; to_date: string }; Returns: Json }
      admin_vendor_list: { Args: { q?: string; wanted_status?: string | null; category?: string | null; business_kind?: string | null; registered_from?: string | null; registered_to?: string | null; sort_by?: string; page_number?: number; page_size?: number; review_queue?: boolean }; Returns: Json }
      catalog_settlement_preview: { Args: { supplier: string; from_day: string; through_day: string; selected?: string[] | null; page_number?: number }; Returns: Json }
      catalog_settlement_command: { Args: { target: string | null; supplier: string; side: string; operation: string; expected_revision: number; request_id: string; body?: Json }; Returns: Json }
      catalog_settlement_statement: { Args: { target: string; side: string }; Returns: Json }
      catalog_settlement_proof: { Args: { target: string }; Returns: Json }
      catalog_settlement_list: { Args: { side: string; supplier?: string | null; from_day?: string | null; through_day?: string | null; state?: string | null; order_search?: string; settlement_search?: string; page_number?: number }; Returns: Json }
      supplier_invoice_candidates: { Args: { side: string; supplier: string; target?: string | null; search?: string; page_number?: number }; Returns: Json }
      supplier_invoice_register_original: { Args: { target: string; side: string; object_path: string; filename: string }; Returns: Json }
      supplier_invoice_original: { Args: { target: string; side: string; version_number: number }; Returns: Json }
      supplier_invoice_command: { Args: { target: string | null; supplier: string; side: string; action: string; expected_revision: number; request_id: string; body?: Json }; Returns: Json }
      supplier_invoice_detail: { Args: { target: string; side: string }; Returns: Json }
      supplier_invoice_list: { Args: { side: string; supplier?: string | null; status_filter?: string | null; search?: string; from_date?: string | null; to_date?: string | null; page_number?: number }; Returns: Json }
      admin_vendor_documents: { Args: { target?: string | null; page_number?: number }; Returns: Json }
      vendor_category_request_list: { Args: { side: string; supplier?: string | null; status_filter?: string | null; category?: string | null; search?: string; from_date?: string | null; to_date?: string | null; page_number?: number }; Returns: Json }
      vendor_category_request_detail: { Args: { target: string; side: string }; Returns: Json }
      vendor_category_request_command: { Args: { target: string | null; supplier: string; category: string; side: string; action: string; expected_revision: number; request_id: string; body?: Json }; Returns: Json }
      vendor_category_permissions: { Args: { target: string }; Returns: Json }
      vendor_documents_status: { Args: { target: string }; Returns: Json }
      vendor_document_location: { Args: { target: string; evidence: string }; Returns: Json }
      vendor_register_document: { Args: { target: string; document_type: string; storage_path: string; request_id: string; category_request?: string | null; replaces?: string | null }; Returns: Json }
      vendor_verification_storage: { Args: { target: string }; Returns: Json }
      vendor_onboarding_status: { Args: { target: string }; Returns: Json }
      vendor_submit_onboarding: { Args: { target: string; expected_updated_at: string; request_id: string }; Returns: Json }
      admin_vendor_profile: { Args: { target: string }; Returns: Json }
      admin_vendor_document_location: { Args: { evidence: string }; Returns: Json }
      admin_vendor_evidence_queue: { Args: { evidence_type: string; page_number?: number; page_size?: number }; Returns: Json }
      admin_review_vendor: { Args: { target: string; operation: string; note: string | null; attest?: boolean }; Returns: undefined }
      admin_vendor_category_verification: { Args: { target: string }; Returns: Json }
      admin_review_vendor_evidence_dated: { Args: { target: string; evidence: string; operation: string; note: string | null; valid_until?: string | null }; Returns: undefined }
      admin_review_vendor_evidence: { Args: { target: string; evidence: string; operation: string; note?: string | null }; Returns: undefined }
      admin_vendor_operational_list: { Args: { resource: string; target?: string | null; q?: string; page_number?: number; page_size?: number }; Returns: Json }
      admin_adjust_vendor_inventory: { Args: { target: string; delta: number; reason: string }; Returns: number }
      admin_vendor_product_detail: { Args: { target: string }; Returns: Json }
      admin_vendor_dataset_list: { Args: { q?: string; supplier?: string | null; category?: string | null; review_status?: string | null; stock?: string | null; images?: string | null; page_number?: number }; Returns: Json }
      admin_vendor_dataset_detail: { Args: { target: string }; Returns: Json }
      admin_vendor_dataset_gallery: { Args: { target: string }; Returns: Json }
      admin_vendor_dataset_media_locations: { Args: { media_ids: string[] }; Returns: Json }
      admin_review_vendor_dataset: { Args: { target: string; operation: string; note: string; correction_topics: string[]; expected_updated_at: string }; Returns: undefined }
      vendor_dataset_history: { Args: { target: string }; Returns: Json }
      admin_vendor_order_detail: { Args: { target: string }; Returns: Json }
      vendor_support_config: { Args: { side: string; supplier?: string | null }; Returns: Json }
      vendor_support_record_candidates: { Args: { side: string; supplier: string; kind: string; search?: string; page_number?: number }; Returns: Json }
      vendor_return_record: { Args: { target: string; side: string }; Returns: Json }
      admin_vendor_archived_record: { Args: { target: string; kind: string }; Returns: Json }
      vendor_support_list: { Args: { side: string; supplier?: string | null; search?: string; category_filter?: string | null; priority_filter?: string | null; status_filter?: string | null; from_day?: string | null; through_day?: string | null; page_number?: number }; Returns: Json }
      vendor_support_detail: { Args: { target: string; side: string; before_message?: string | null }; Returns: Json }
      vendor_support_command: { Args: { target: string | null; supplier: string; side: string; operation: string; expected_revision: number; request_id: string; body?: Json }; Returns: Json }
      vendor_support_mark_read: { Args: { target: string; side: string; seen_revision: number }; Returns: undefined }
      admin_vendor_support_thread: { Args: { target: string }; Returns: Json }
      admin_update_vendor_support: { Args: { target: string; body: string; priority: string; state: string }; Returns: undefined }
      admin_vendor_product_media: { Args: { target: string; evidence?: string }; Returns: Json }
      admin_review_vendor_product: { Args: { target: string; operation: string; note: string | null; price_paise?: number | null }; Returns: undefined }
      admin_vendor_storage_settings: { Args: Record<never, never>; Returns: Json }
      admin_vendor_category_attributes: { Args: { category: string }; Returns: Json }
      admin_save_vendor_category_attribute: { Args: { category: string; attribute: string | null; definition: Json; choices: Json }; Returns: string }
      admin_set_vendor_storage: { Args: { documents: string | null; media: string | null }; Returns: undefined }
      adjust_inventory: { Args: { p_variant_id:string;p_delta:number;p_reason:string;p_type?:string }; Returns: Database['public']['Tables']['inventory']['Row'] }
      update_order_status: { Args: { p_order_id:string;p_status:Database['public']['Enums']['order_status'];p_note?:string|null }; Returns: Database['public']['Tables']['orders']['Row'] }
      search_catalog: { Args: { p_page?: number; p_page_size?: number; p_query?: string | null; p_category?: string | null; p_fabric?: string | null; p_occasion?: string | null; p_colour?: string | null; p_collection?: string | null; p_subcategory?: string | null; p_max_price_paise?: number | null; p_new_only?: boolean; p_bestsellers_only?: boolean; p_sort?: string; p_slug?: string | null; p_ids?: string[] | null }; Returns: Json }
    }
    Enums: {
      app_role: 'customer' | 'admin' | 'catalogue_staff' | 'warehouse_staff' | 'support_staff' | 'reporting_staff'
      product_status: 'draft' | 'published' | 'archived'
      order_status: 'pending' | 'confirmed' | 'processing' | 'packed' | 'shipped' | 'out_for_delivery' | 'delivered' | 'cancelled' | 'return_requested' | 'returned' | 'refunded'
      payment_status: 'pending' | 'authorised' | 'paid' | 'failed' | 'refunded' | 'partially_refunded'
      fulfilment_status: 'unfulfilled' | 'processing' | 'shipped' | 'delivered' | 'returned'
    }
    CompositeTypes: Record<never, never>
  }
}
