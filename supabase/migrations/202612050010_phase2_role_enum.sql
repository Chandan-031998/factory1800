-- Phase 2 admin role names. Existing values remain for backward compatibility.
alter type public.app_role add value if not exists 'super_admin';
alter type public.app_role add value if not exists 'admin';
alter type public.app_role add value if not exists 'product_manager';
alter type public.app_role add value if not exists 'inventory_manager';
alter type public.app_role add value if not exists 'customer_support';
