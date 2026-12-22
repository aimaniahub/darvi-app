-- Privileged RPCs are callable by authenticated app users only.
revoke execute on function public.approve_employee_request(bigint, boolean, text) from anon;
revoke execute on function public.cancel_expense(bigint, text) from anon;
revoke execute on function public.convert_lead_to_customer(bigint) from anon;
revoke execute on function public.convert_quotation_to_sale(bigint, uuid, text, bigint) from anon;
revoke execute on function public.create_pos_sale(uuid, bigint, text, text, text, jsonb, jsonb, double precision, text, text, bigint, text) from anon;
revoke execute on function public.create_purchase_invoice(uuid, bigint, jsonb, double precision, bigint, text) from anon;
revoke execute on function public.get_hr_report_summary(integer, integer) from anon;
revoke execute on function public.get_workspace_settings() from anon;
revoke execute on function public.post_account_transaction(uuid, bigint, bigint, double precision, text) from anon;
revoke execute on function public.process_sale_return(uuid, bigint, jsonb, bigint, text) from anon;
revoke execute on function public.record_expense(uuid, text, double precision, bigint, text, text, text) from anon;
revoke execute on function public.record_party_payment(uuid, text, bigint, bigint, double precision, text, text, text, text) from anon;
revoke execute on function public.void_sale_with_audit(bigint, text) from anon;

grant execute on function public.approve_employee_request(bigint, boolean, text) to authenticated;
grant execute on function public.cancel_expense(bigint, text) to authenticated;
grant execute on function public.convert_lead_to_customer(bigint) to authenticated;
grant execute on function public.convert_quotation_to_sale(bigint, uuid, text, bigint) to authenticated;
grant execute on function public.create_pos_sale(uuid, bigint, text, text, text, jsonb, jsonb, double precision, text, text, bigint, text) to authenticated;
grant execute on function public.create_purchase_invoice(uuid, bigint, jsonb, double precision, bigint, text) to authenticated;
grant execute on function public.get_hr_report_summary(integer, integer) to authenticated;
grant execute on function public.get_workspace_settings() to authenticated;
grant execute on function public.post_account_transaction(uuid, bigint, bigint, double precision, text) to authenticated;
grant execute on function public.process_sale_return(uuid, bigint, jsonb, bigint, text) to authenticated;
grant execute on function public.record_expense(uuid, text, double precision, bigint, text, text, text) to authenticated;
grant execute on function public.record_party_payment(uuid, text, bigint, bigint, double precision, text, text, text, text) to authenticated;
grant execute on function public.void_sale_with_audit(bigint, text) to authenticated;
