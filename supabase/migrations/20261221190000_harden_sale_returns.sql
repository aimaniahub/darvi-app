-- Prevent repeated returns from exceeding the originally sold quantity.
alter table public.sale_items
  add column if not exists returned_qty integer not null default 0;

create index if not exists idx_sale_items_sale_id on public.sale_items(sale_id);

create or replace function public.process_sale_return(
  p_idempotency_key uuid,
  p_sale_id bigint,
  p_items jsonb,
  p_refund_account_id bigint default null,
  p_reason text default 'Customer return'
) returns jsonb
language plpgsql security definer
set search_path = public, private, pg_temp
as $function$
declare
  v_emp_id bigint := private.current_employee_id();
  v_ws bigint := private.current_workspace_id();
  v_sale record;
  v_item jsonb;
  v_si record;
  v_ret_qty integer;
  v_refund_amt double precision := 0.0;
  v_new_stock integer;
  v_group uuid := gen_random_uuid();
  v_all_returned boolean;
begin
  if v_emp_id is null or v_ws is null then raise exception 'Unauthorized'; end if;
  if not (private.has_permission('pos', 'edit') or private.current_employee_role() in ('admin','manager')) then
    raise exception 'Forbidden: return permission required';
  end if;
  select * into v_sale from public.sales where id = p_sale_id and workspace_id = v_ws for update;
  if not found then raise exception 'Sale not found'; end if;
  if v_sale.status in ('cancelled','returned') then raise exception 'Sale is not eligible for return'; end if;

  for v_item in select * from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) loop
    v_ret_qty := coalesce((v_item->>'qty')::integer, 0);
    if v_ret_qty <= 0 then continue; end if;
    select * into v_si from public.sale_items
      where id = (v_item->>'sale_item_id')::bigint and sale_id = p_sale_id for update;
    if not found then raise exception 'Sale item % not found', v_item->>'sale_item_id'; end if;
    if v_ret_qty > v_si.qty - coalesce(v_si.returned_qty, 0) then
      raise exception 'Return quantity exceeds available quantity for %', v_si.name_snapshot;
    end if;
    v_refund_amt := v_refund_amt + round(((v_si.line_total / greatest(v_si.qty, 1)) * v_ret_qty)::numeric, 2)::double precision;
    update public.sale_items set returned_qty = coalesce(returned_qty, 0) + v_ret_qty where id = v_si.id;
    update public.products set stock_qty = stock_qty + v_ret_qty, updated_by = auth.uid()
      where id = v_si.product_id and workspace_id = v_ws returning stock_qty into v_new_stock;
    insert into public.stock_movements(workspace_id, product_id, type, qty_change, reason, reference_type, reference_id, employee_id, unit_cost, balance_after, created_by)
      values(v_ws, v_si.product_id, 'return', v_ret_qty, coalesce(p_reason,'Sale Return') || ' (' || v_sale.invoice_no || ')', 'sale_return', v_sale.invoice_no, v_emp_id, v_si.cost_snapshot, v_new_stock, auth.uid());
  end loop;
  if v_refund_amt <= 0 then raise exception 'No valid return items provided'; end if;
  select bool_and(coalesce(returned_qty,0) >= qty) into v_all_returned from public.sale_items where sale_id = p_sale_id;
  update public.sales set status = case when coalesce(v_all_returned,false) then 'returned' else 'partially_returned' end,
    notes = coalesce(notes || E'\n','') || 'Return: ' || coalesce(p_reason,'Customer return'), updated_at = now() where id = p_sale_id;
  if p_refund_account_id is not null then
    update public.accounts set balance = balance - v_refund_amt where id = p_refund_account_id and workspace_id = v_ws;
    insert into public.payments(workspace_id, party_type, party_id, account_id, amount, direction, payment_method, reference_type, reference_id, reference_no, notes, idempotency_key, created_by)
      values(v_ws, 'customer', coalesce(v_sale.customer_id,0), p_refund_account_id, v_refund_amt, 'out', 'cash', 'sale_return', p_sale_id, v_sale.invoice_no, p_reason, p_idempotency_key, auth.uid());
  end if;
  insert into public.ledger_entries(workspace_id, account_id, entry_type, category, amount, debit, credit, transaction_group_id, party_type, party_id, reference_type, reference_id, description, created_by)
    values(v_ws,null,'debit','sales_return',v_refund_amt,v_refund_amt,0,v_group,'customer',v_sale.customer_id,'sale',p_sale_id,'Sales return ' || v_sale.invoice_no,auth.uid()),
          (v_ws,p_refund_account_id,'credit','refund_payout',v_refund_amt,0,v_refund_amt,v_group,'customer',v_sale.customer_id,'sale',p_sale_id,'Refund for ' || v_sale.invoice_no,auth.uid());
  return jsonb_build_object('sale_id',p_sale_id,'invoice_no','RET-' || v_sale.invoice_no,'refund_amount',v_refund_amt,
    'status',case when coalesce(v_all_returned,false) then 'returned' else 'partially_returned' end);
end;
$function$;
