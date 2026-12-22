-- Stage 2.6 Batch 4: Products, Inventory & Procurement Tables
-- (categories, products, product_batches, stock_movements, suppliers,
--  purchases, purchase_invoices, purchase_invoice_items, purchase_returns, purchase_return_items)

SET lock_timeout = '10s';

-- 1. categories
ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.categories FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_categories" ON public.categories;

CREATE POLICY categories_select_ws ON public.categories
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id());

CREATE POLICY categories_insert_ws ON public.categories
  FOR INSERT TO authenticated
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('products', 'create') OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY categories_update_ws ON public.categories
  FOR UPDATE TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('products', 'edit') OR private.current_employee_role() IN ('admin', 'manager'))
  )
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('products', 'edit') OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY categories_delete_admin ON public.categories
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 2. products
ALTER TABLE public.products ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.products FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_products" ON public.products;

CREATE POLICY products_select_ws ON public.products
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id());

CREATE POLICY products_insert_ws ON public.products
  FOR INSERT TO authenticated
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('products', 'create') OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY products_update_ws ON public.products
  FOR UPDATE TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('products', 'edit') OR private.has_permission('inventory', 'edit') OR private.current_employee_role() IN ('admin', 'manager'))
  )
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('products', 'edit') OR private.has_permission('inventory', 'edit') OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY products_delete_admin ON public.products
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 3. product_batches
ALTER TABLE public.product_batches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_batches FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_product_batches" ON public.product_batches;

CREATE POLICY product_batches_select_ws ON public.product_batches
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id());

CREATE POLICY product_batches_insert_ws ON public.product_batches
  FOR INSERT TO authenticated
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('inventory', 'create') OR private.has_permission('purchases', 'create') OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY product_batches_update_ws ON public.product_batches
  FOR UPDATE TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('inventory', 'edit') OR private.has_permission('pos', 'create') OR private.current_employee_role() IN ('admin', 'manager'))
  )
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('inventory', 'edit') OR private.has_permission('pos', 'create') OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY product_batches_delete_admin ON public.product_batches
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 4. stock_movements (immutable stock ledger)
ALTER TABLE public.stock_movements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.stock_movements FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_stock_movements" ON public.stock_movements;

CREATE POLICY stock_movements_select_ws ON public.stock_movements
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id());

CREATE POLICY stock_movements_insert_ws ON public.stock_movements
  FOR INSERT TO authenticated
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('inventory', 'create') OR private.has_permission('pos', 'create') OR private.has_permission('purchases', 'create') OR private.current_employee_role() IN ('admin', 'manager'))
  );

-- 5. suppliers
ALTER TABLE public.suppliers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.suppliers FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_suppliers" ON public.suppliers;

CREATE POLICY suppliers_select_ws ON public.suppliers
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id());

CREATE POLICY suppliers_insert_ws ON public.suppliers
  FOR INSERT TO authenticated
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('parties', 'create') OR private.has_permission('purchases', 'create') OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY suppliers_update_ws ON public.suppliers
  FOR UPDATE TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('parties', 'edit') OR private.has_permission('purchases', 'edit') OR private.current_employee_role() IN ('admin', 'manager'))
  )
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('parties', 'edit') OR private.has_permission('purchases', 'edit') OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY suppliers_delete_admin ON public.suppliers
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 6. purchases
ALTER TABLE public.purchases ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.purchases FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_purchases" ON public.purchases;

CREATE POLICY purchases_select_ws ON public.purchases
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id() AND (private.has_permission('purchases', 'view') OR private.current_employee_role() IN ('admin', 'manager')));

CREATE POLICY purchases_insert_ws ON public.purchases
  FOR INSERT TO authenticated
  WITH CHECK (workspace_id = private.current_workspace_id() AND (private.has_permission('purchases', 'create') OR private.current_employee_role() IN ('admin', 'manager')));

CREATE POLICY purchases_update_ws ON public.purchases
  FOR UPDATE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND (private.has_permission('purchases', 'edit') OR private.current_employee_role() IN ('admin', 'manager')))
  WITH CHECK (workspace_id = private.current_workspace_id() AND (private.has_permission('purchases', 'edit') OR private.current_employee_role() IN ('admin', 'manager')));

CREATE POLICY purchases_delete_admin ON public.purchases
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 7. purchase_invoices
ALTER TABLE public.purchase_invoices ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.purchase_invoices FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_purchase_invoices" ON public.purchase_invoices;

CREATE POLICY purchase_invoices_select_ws ON public.purchase_invoices
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id() AND (private.has_permission('purchases', 'view') OR private.current_employee_role() IN ('admin', 'manager')));

CREATE POLICY purchase_invoices_insert_ws ON public.purchase_invoices
  FOR INSERT TO authenticated
  WITH CHECK (workspace_id = private.current_workspace_id() AND (private.has_permission('purchases', 'create') OR private.current_employee_role() IN ('admin', 'manager')));

CREATE POLICY purchase_invoices_update_ws ON public.purchase_invoices
  FOR UPDATE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND (private.has_permission('purchases', 'edit') OR private.current_employee_role() IN ('admin', 'manager')))
  WITH CHECK (workspace_id = private.current_workspace_id() AND (private.has_permission('purchases', 'edit') OR private.current_employee_role() IN ('admin', 'manager')));

CREATE POLICY purchase_invoices_delete_admin ON public.purchase_invoices
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 8. purchase_invoice_items (ownership via parent purchase_invoices)
ALTER TABLE public.purchase_invoice_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.purchase_invoice_items FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_purchase_invoice_items" ON public.purchase_invoice_items;

CREATE POLICY purchase_invoice_items_select_ws ON public.purchase_invoice_items
  FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.purchase_invoices pi
      WHERE pi.id = purchase_invoice_id
        AND pi.workspace_id = private.current_workspace_id()
    )
    AND (private.has_permission('purchases', 'view') OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY purchase_invoice_items_insert_ws ON public.purchase_invoice_items
  FOR INSERT TO authenticated
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.purchase_invoices pi
      WHERE pi.id = purchase_invoice_id
        AND pi.workspace_id = private.current_workspace_id()
    )
    AND (private.has_permission('purchases', 'create') OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY purchase_invoice_items_update_ws ON public.purchase_invoice_items
  FOR UPDATE TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.purchase_invoices pi
      WHERE pi.id = purchase_invoice_id
        AND pi.workspace_id = private.current_workspace_id()
    )
    AND (private.has_permission('purchases', 'edit') OR private.current_employee_role() IN ('admin', 'manager'))
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.purchase_invoices pi
      WHERE pi.id = purchase_invoice_id
        AND pi.workspace_id = private.current_workspace_id()
    )
  );

CREATE POLICY purchase_invoice_items_delete_admin ON public.purchase_invoice_items
  FOR DELETE TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.purchase_invoices pi
      WHERE pi.id = purchase_invoice_id
        AND pi.workspace_id = private.current_workspace_id()
    )
    AND private.current_employee_role() = 'admin'
  );

-- 9. purchase_returns
ALTER TABLE public.purchase_returns ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.purchase_returns FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_purchase_returns" ON public.purchase_returns;

CREATE POLICY purchase_returns_select_ws ON public.purchase_returns
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id() AND (private.has_permission('purchases', 'view') OR private.current_employee_role() IN ('admin', 'manager')));

CREATE POLICY purchase_returns_insert_ws ON public.purchase_returns
  FOR INSERT TO authenticated
  WITH CHECK (workspace_id = private.current_workspace_id() AND (private.has_permission('purchases', 'create') OR private.current_employee_role() IN ('admin', 'manager')));

CREATE POLICY purchase_returns_update_ws ON public.purchase_returns
  FOR UPDATE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND (private.has_permission('purchases', 'edit') OR private.current_employee_role() IN ('admin', 'manager')))
  WITH CHECK (workspace_id = private.current_workspace_id() AND (private.has_permission('purchases', 'edit') OR private.current_employee_role() IN ('admin', 'manager')));

CREATE POLICY purchase_returns_delete_admin ON public.purchase_returns
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 10. purchase_return_items (ownership via parent purchase_returns)
ALTER TABLE public.purchase_return_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.purchase_return_items FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_purchase_return_items" ON public.purchase_return_items;

CREATE POLICY purchase_return_items_select_ws ON public.purchase_return_items
  FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.purchase_returns pr
      WHERE pr.id = purchase_return_id
        AND pr.workspace_id = private.current_workspace_id()
    )
    AND (private.has_permission('purchases', 'view') OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY purchase_return_items_insert_ws ON public.purchase_return_items
  FOR INSERT TO authenticated
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.purchase_returns pr
      WHERE pr.id = purchase_return_id
        AND pr.workspace_id = private.current_workspace_id()
    )
    AND (private.has_permission('purchases', 'create') OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY purchase_return_items_update_ws ON public.purchase_return_items
  FOR UPDATE TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.purchase_returns pr
      WHERE pr.id = purchase_return_id
        AND pr.workspace_id = private.current_workspace_id()
    )
    AND (private.has_permission('purchases', 'edit') OR private.current_employee_role() IN ('admin', 'manager'))
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.purchase_returns pr
      WHERE pr.id = purchase_return_id
        AND pr.workspace_id = private.current_workspace_id()
    )
  );

CREATE POLICY purchase_return_items_delete_admin ON public.purchase_return_items
  FOR DELETE TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.purchase_returns pr
      WHERE pr.id = purchase_return_id
        AND pr.workspace_id = private.current_workspace_id()
    )
    AND private.current_employee_role() = 'admin'
  );
