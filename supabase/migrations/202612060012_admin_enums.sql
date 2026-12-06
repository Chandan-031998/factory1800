alter type public.order_status add value if not exists 'packed' after 'processing';
alter type public.order_status add value if not exists 'out_for_delivery' after 'shipped';
alter type public.order_status add value if not exists 'return_requested' after 'delivered';
alter type public.order_status add value if not exists 'refunded' after 'returned';

alter table public.inventory_transactions drop constraint if exists inventory_transactions_transaction_type_check;
alter table public.inventory_transactions add constraint inventory_transactions_transaction_type_check
  check (transaction_type in ('initial','addition','adjustment','damaged','reservation','release','sale','return'));
