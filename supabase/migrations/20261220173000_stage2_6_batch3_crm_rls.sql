-- Stage 2.6 Batch 3: Customers & CRM Tables
-- (customers, leads, site_visits, lead_activities, crm_follow_ups, crm_documents)

SET lock_timeout = '10s';

-- 1. customers
ALTER TABLE public.customers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customers FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_customers" ON public.customers;

CREATE POLICY customers_select_ws ON public.customers
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id());

CREATE POLICY customers_insert_ws ON public.customers
  FOR INSERT TO authenticated
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('parties', 'create') OR private.has_permission('pos', 'create') OR private.has_permission('crm', 'create'))
  );

CREATE POLICY customers_update_ws ON public.customers
  FOR UPDATE TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('parties', 'edit') OR private.has_permission('pos', 'create') OR private.has_permission('crm', 'edit'))
  )
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('parties', 'edit') OR private.has_permission('pos', 'create') OR private.has_permission('crm', 'edit'))
  );

CREATE POLICY customers_delete_admin ON public.customers
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 2. leads
ALTER TABLE public.leads ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.leads FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_leads" ON public.leads;

CREATE POLICY leads_select_crm ON public.leads
  FOR SELECT TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('crm', 'view') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer', 'agronomist'))
  );

CREATE POLICY leads_insert_crm ON public.leads
  FOR INSERT TO authenticated
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('crm', 'create') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer', 'agronomist'))
  );

CREATE POLICY leads_update_crm ON public.leads
  FOR UPDATE TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('crm', 'edit') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer', 'agronomist'))
  )
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('crm', 'edit') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer', 'agronomist'))
  );

CREATE POLICY leads_delete_mgr ON public.leads
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'));

-- 3. site_visits
ALTER TABLE public.site_visits ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.site_visits FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_site_visits" ON public.site_visits;

CREATE POLICY site_visits_select_crm ON public.site_visits
  FOR SELECT TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('crm', 'view') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer', 'agronomist'))
  );

CREATE POLICY site_visits_insert_crm ON public.site_visits
  FOR INSERT TO authenticated
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('crm', 'create') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer', 'agronomist'))
  );

CREATE POLICY site_visits_update_crm ON public.site_visits
  FOR UPDATE TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('crm', 'edit') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer', 'agronomist'))
  )
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('crm', 'edit') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer', 'agronomist'))
  );

CREATE POLICY site_visits_delete_mgr ON public.site_visits
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'));

-- 4. lead_activities
ALTER TABLE public.lead_activities ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.lead_activities FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_lead_activities" ON public.lead_activities;

CREATE POLICY lead_activities_select_crm ON public.lead_activities
  FOR SELECT TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('crm', 'view') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer', 'agronomist'))
  );

CREATE POLICY lead_activities_insert_crm ON public.lead_activities
  FOR INSERT TO authenticated
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('crm', 'create') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer', 'agronomist'))
  );

CREATE POLICY lead_activities_delete_mgr ON public.lead_activities
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'));

-- 5. crm_follow_ups
ALTER TABLE public.crm_follow_ups ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.crm_follow_ups FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_crm_follow_ups" ON public.crm_follow_ups;

CREATE POLICY crm_follow_ups_select_crm ON public.crm_follow_ups
  FOR SELECT TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('crm', 'view') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer', 'agronomist'))
  );

CREATE POLICY crm_follow_ups_insert_crm ON public.crm_follow_ups
  FOR INSERT TO authenticated
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('crm', 'create') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer', 'agronomist'))
  );

CREATE POLICY crm_follow_ups_update_crm ON public.crm_follow_ups
  FOR UPDATE TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('crm', 'edit') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer', 'agronomist'))
  )
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('crm', 'edit') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer', 'agronomist'))
  );

CREATE POLICY crm_follow_ups_delete_mgr ON public.crm_follow_ups
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'));

-- 6. crm_documents
ALTER TABLE public.crm_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.crm_documents FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_crm_documents" ON public.crm_documents;

CREATE POLICY crm_documents_select_crm ON public.crm_documents
  FOR SELECT TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('crm', 'view') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer', 'agronomist'))
  );

CREATE POLICY crm_documents_insert_crm ON public.crm_documents
  FOR INSERT TO authenticated
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('crm', 'create') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer', 'agronomist'))
  );

CREATE POLICY crm_documents_delete_mgr ON public.crm_documents
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'));
