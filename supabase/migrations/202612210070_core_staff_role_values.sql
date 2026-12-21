-- PostgreSQL requires these values to commit before they can be used by 071.
alter type public.app_role add value if not exists 'catalogue_staff';
alter type public.app_role add value if not exists 'warehouse_staff';
alter type public.app_role add value if not exists 'support_staff';
alter type public.app_role add value if not exists 'reporting_staff';
