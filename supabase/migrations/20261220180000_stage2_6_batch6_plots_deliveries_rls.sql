-- Stage 2.6 Batch 6: Quotations, Bookings, Plots & Deliveries
-- (projects, plots, quotations, quotation_items, plot_bookings, booking_installments, delivery_orders, delivery_order_items)

SET lock_timeout = '10s';

-- 1. projects
ALTER TABLE public.projects ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.projects FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_projects" ON public.projects;

CREATE POLICY projects_select_ws ON public.projects
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id());

CREATE POLICY projects_insert_plots ON public.projects
  FOR INSERT TO authenticated
  WITH CHECK (workspace_id = private.current_workspace_id() AND (private.has_permission('plots', 'create') OR private.current_employee_role() IN ('admin', 'manager')));

CREATE POLICY projects_update_plots ON public.projects
  FOR UPDATE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND (private.has_permission('plots', 'edit') OR private.current_employee_role() IN ('admin', 'manager')))
  WITH CHECK (workspace_id = private.current_workspace_id() AND (private.has_permission('plots', 'edit') OR private.current_employee_role() IN ('admin', 'manager')));

CREATE POLICY projects_delete_admin ON public.projects
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 2. plots
ALTER TABLE public.plots ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.plots FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_plots" ON public.plots;

CREATE POLICY plots_select_ws ON public.plots
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id());

CREATE POLICY plots_insert_plots ON public.plots
  FOR INSERT TO authenticated
  WITH CHECK (workspace_id = private.current_workspace_id() AND (private.has_permission('plots', 'create') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer', 'agronomist')));

CREATE POLICY plots_update_plots ON public.plots
  FOR UPDATE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND (private.has_permission('plots', 'edit') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer', 'agronomist')))
  WITH CHECK (workspace_id = private.current_workspace_id() AND (private.has_permission('plots', 'edit') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer', 'agronomist')));

CREATE POLICY plots_delete_admin ON public.plots
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 3. quotations
ALTER TABLE public.quotations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.quotations FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_quotations" ON public.quotations;

CREATE POLICY quotations_select_ws ON public.quotations
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id() AND (private.has_permission('quotations', 'view') OR private.current_employee_role() IN ('admin', 'manager')));

CREATE POLICY quotations_insert_ws ON public.quotations
  FOR INSERT TO authenticated
  WITH CHECK (workspace_id = private.current_workspace_id() AND (private.has_permission('quotations', 'create') OR private.current_employee_role() IN ('admin', 'manager')));

CREATE POLICY quotations_update_ws ON public.quotations
  FOR UPDATE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND (private.has_permission('quotations', 'edit') OR private.current_employee_role() IN ('admin', 'manager')))
  WITH CHECK (workspace_id = private.current_workspace_id() AND (private.has_permission('quotations', 'edit') OR private.current_employee_role() IN ('admin', 'manager')));

CREATE POLICY quotations_delete_admin ON public.quotations
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 4. quotation_items (via parent quotations)
ALTER TABLE public.quotation_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.quotation_items FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_quotation_items" ON public.quotation_items;

CREATE POLICY quotation_items_select_ws ON public.quotation_items
  FOR SELECT TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.quotations q WHERE q.id = quotation_id AND q.workspace_id = private.current_workspace_id())
    AND (private.has_permission('quotations', 'view') OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY quotation_items_insert_ws ON public.quotation_items
  FOR INSERT TO authenticated
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.quotations q WHERE q.id = quotation_id AND q.workspace_id = private.current_workspace_id())
    AND (private.has_permission('quotations', 'create') OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY quotation_items_update_ws ON public.quotation_items
  FOR UPDATE TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.quotations q WHERE q.id = quotation_id AND q.workspace_id = private.current_workspace_id())
    AND (private.has_permission('quotations', 'edit') OR private.current_employee_role() IN ('admin', 'manager'))
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.quotations q WHERE q.id = quotation_id AND q.workspace_id = private.current_workspace_id())
  );

CREATE POLICY quotation_items_delete_admin ON public.quotation_items
  FOR DELETE TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.quotations q WHERE q.id = quotation_id AND q.workspace_id = private.current_workspace_id())
    AND private.current_employee_role() = 'admin'
  );

-- 5. plot_bookings
ALTER TABLE public.plot_bookings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.plot_bookings FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_plot_bookings" ON public.plot_bookings;

CREATE POLICY plot_bookings_select_ws ON public.plot_bookings
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id() AND (private.has_permission('plots', 'view') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer')));

CREATE POLICY plot_bookings_insert_ws ON public.plot_bookings
  FOR INSERT TO authenticated
  WITH CHECK (workspace_id = private.current_workspace_id() AND (private.has_permission('plots', 'create') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer')));

CREATE POLICY plot_bookings_update_ws ON public.plot_bookings
  FOR UPDATE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND (private.has_permission('plots', 'edit') OR private.current_employee_role() IN ('admin', 'manager')))
  WITH CHECK (workspace_id = private.current_workspace_id() AND (private.has_permission('plots', 'edit') OR private.current_employee_role() IN ('admin', 'manager')));

CREATE POLICY plot_bookings_delete_admin ON public.plot_bookings
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 6. booking_installments (via parent plot_bookings)
ALTER TABLE public.booking_installments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.booking_installments FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_booking_installments" ON public.booking_installments;

CREATE POLICY booking_installments_select_ws ON public.booking_installments
  FOR SELECT TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.plot_bookings pb WHERE pb.id = booking_id AND pb.workspace_id = private.current_workspace_id())
    AND (private.has_permission('plots', 'view') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer'))
  );

CREATE POLICY booking_installments_insert_ws ON public.booking_installments
  FOR INSERT TO authenticated
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.plot_bookings pb WHERE pb.id = booking_id AND pb.workspace_id = private.current_workspace_id())
    AND (private.has_permission('plots', 'create') OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY booking_installments_update_ws ON public.booking_installments
  FOR UPDATE TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.plot_bookings pb WHERE pb.id = booking_id AND pb.workspace_id = private.current_workspace_id())
    AND (private.has_permission('plots', 'edit') OR private.current_employee_role() IN ('admin', 'manager'))
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.plot_bookings pb WHERE pb.id = booking_id AND pb.workspace_id = private.current_workspace_id())
  );

CREATE POLICY booking_installments_delete_admin ON public.booking_installments
  FOR DELETE TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.plot_bookings pb WHERE pb.id = booking_id AND pb.workspace_id = private.current_workspace_id())
    AND private.current_employee_role() = 'admin'
  );

-- 7. delivery_orders
ALTER TABLE public.delivery_orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.delivery_orders FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_delivery_orders" ON public.delivery_orders;

CREATE POLICY delivery_orders_select_ws ON public.delivery_orders
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id() AND (private.has_permission('deliveries', 'view') OR private.has_permission('pos', 'view') OR private.current_employee_role() IN ('admin', 'manager')));

CREATE POLICY delivery_orders_insert_ws ON public.delivery_orders
  FOR INSERT TO authenticated
  WITH CHECK (workspace_id = private.current_workspace_id() AND (private.has_permission('deliveries', 'create') OR private.has_permission('pos', 'create') OR private.current_employee_role() IN ('admin', 'manager')));

CREATE POLICY delivery_orders_update_ws ON public.delivery_orders
  FOR UPDATE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND (private.has_permission('deliveries', 'edit') OR private.current_employee_role() IN ('admin', 'manager')))
  WITH CHECK (workspace_id = private.current_workspace_id() AND (private.has_permission('deliveries', 'edit') OR private.current_employee_role() IN ('admin', 'manager')));

CREATE POLICY delivery_orders_delete_admin ON public.delivery_orders
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 8. delivery_order_items (via parent delivery_orders)
ALTER TABLE public.delivery_order_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.delivery_order_items FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_delivery_order_items" ON public.delivery_order_items;

CREATE POLICY delivery_order_items_select_ws ON public.delivery_order_items
  FOR SELECT TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.delivery_orders d WHERE d.id = delivery_order_id AND d.workspace_id = private.current_workspace_id())
    AND (private.has_permission('deliveries', 'view') OR private.has_permission('pos', 'view') OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY delivery_order_items_insert_ws ON public.delivery_order_items
  FOR INSERT TO authenticated
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.delivery_orders d WHERE d.id = delivery_order_id AND d.workspace_id = private.current_workspace_id())
    AND (private.has_permission('deliveries', 'create') OR private.has_permission('pos', 'create') OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY delivery_order_items_update_ws ON public.delivery_order_items
  FOR UPDATE TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.delivery_orders d WHERE d.id = delivery_order_id AND d.workspace_id = private.current_workspace_id())
    AND (private.has_permission('deliveries', 'edit') OR private.current_employee_role() IN ('admin', 'manager'))
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.delivery_orders d WHERE d.id = delivery_order_id AND d.workspace_id = private.current_workspace_id())
  );

CREATE POLICY delivery_order_items_delete_admin ON public.delivery_order_items
  FOR DELETE TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.delivery_orders d WHERE d.id = delivery_order_id AND d.workspace_id = private.current_workspace_id())
    AND private.current_employee_role() = 'admin'
  );
