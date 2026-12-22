import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/supabase_client_provider.dart';
import '../../domain/entities/vikshha_entities.dart';
import '../../domain/repositories/repositories.dart';

class SupabaseCrmRepository implements CrmRepository {
  SupabaseClient get _sb => SupabaseClientProvider.client;

  @override
  Future<List<Lead>> getLeads({
    int workspaceId = 1,
    String? stage,
    int? employeeId,
    String? source,
    String? priority,
    String? query,
  }) async {
    var q = _sb.from('leads').select().eq('workspace_id', workspaceId);
    if (stage != null && stage.isNotEmpty && stage != 'all') {
      q = q.eq('status', stage);
    }
    if (employeeId != null) q = q.eq('assigned_employee_id', employeeId);
    if (source != null && source.isNotEmpty && source != 'all') {
      q = q.eq('source', source);
    }
    if (priority != null && priority.isNotEmpty && priority != 'all') {
      q = q.eq('priority', priority);
    }
    if (query != null && query.trim().isNotEmpty) {
      final s = query.trim();
      q = q.or('name.ilike.%$s%,phone.ilike.%$s%,city.ilike.%$s%');
    }
    final rows = await q.order('updated_at', ascending: false);
    return rows.map<Lead>((r) => Lead.fromJson(Map<String, dynamic>.from(r))).toList();
  }

  @override
  Future<Lead?> getLeadById(int leadId) async {
    final r = await _sb.from('leads').select().eq('id', leadId).maybeSingle();
    return r == null ? null : Lead.fromJson(r);
  }

  @override
  Future<Lead?> checkDuplicateLead({
    required String phone,
    int? excludeId,
    int workspaceId = 1,
  }) async {
    var q = _sb
        .from('leads')
        .select()
        .eq('workspace_id', workspaceId)
        .eq('phone', phone.trim());
    if (excludeId != null) q = q.neq('id', excludeId);
    final r = await q.limit(1).maybeSingle();
    return r == null ? null : Lead.fromJson(r);
  }

  @override
  Future<int> saveLead({
    int? id,
    int workspaceId = 1,
    required String name,
    required String phone,
    String? alternatePhone,
    String? email,
    String? address,
    String? city,
    String? district,
    String source = 'Walk-in',
    String priority = 'medium',
    int? interestedProjectId,
    int? interestedPlotId,
    String? interestedPlotSize,
    double budget = 0.0,
    String? requirements,
    String stage = 'new',
    int? assignedEmployeeId,
    DateTime? nextFollowUpDate,
    String? notes,
  }) async {
    final payload = {
      'workspace_id': workspaceId,
      'name': name.trim(),
      'phone': phone.trim(),
      'alternate_phone': alternatePhone,
      'email': email,
      'address': address,
      'city': city,
      'district': district,
      'source': source,
      'priority': priority,
      'interested_project_id': interestedProjectId,
      'interested_plot_id': interestedPlotId,
      'interested_plot_size': interestedPlotSize,
      'budget': budget,
      'requirements': requirements,
      'status': stage,
      'assigned_employee_id': assignedEmployeeId,
      'next_follow_up_date': nextFollowUpDate?.toIso8601String(),
      'notes': notes,
      'updated_at': DateTime.now().toIso8601String(),
    };
    if (id == null || id == 0) {
      final row = await _sb.from('leads').insert(payload).select('id').single();
      return (row['id'] as num).toInt();
    } else {
      await _sb.from('leads').update(payload).eq('id', id);
      return id;
    }
  }

  @override
  Future<void> updateLeadStage(int leadId, String stage) async {
    await _sb.from('leads').update({
      'status': stage,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', leadId);
  }

  @override
  Future<void> deleteLead(int leadId) async {
    await _sb.from('leads').delete().eq('id', leadId);
  }

  @override
  Future<void> logLeadActivity({
    int workspaceId = 1,
    required int leadId,
    int? employeeId,
    required String activityType,
    required String notes,
  }) async {
    await _sb.from('lead_activities').insert({
      'workspace_id': workspaceId,
      'lead_id': leadId,
      'employee_id': employeeId,
      'activity_type': activityType,
      'notes': notes,
    });
  }

  @override
  Future<List<LeadActivity>> getLeadActivities(int leadId) async {
    final rows = await _sb
        .from('lead_activities')
        .select()
        .eq('lead_id', leadId)
        .order('created_at', ascending: false);
    return rows.map<LeadActivity>((r) => LeadActivity.fromJson(Map<String, dynamic>.from(r))).toList();
  }

  @override
  Future<int> scheduleSiteVisit({
    int workspaceId = 1,
    required int leadId,
    int? projectId,
    int? plotId,
    required DateTime scheduledDate,
    int? conductedByEmployeeId,
    String? feedback,
    String status = 'scheduled',
  }) async {
    final row = await _sb.from('site_visits').insert({
      'workspace_id': workspaceId,
      'lead_id': leadId,
      'project_id': projectId,
      'plot_id': plotId,
      'visit_date': scheduledDate.toIso8601String(),
      'scheduled_date': scheduledDate.toIso8601String(),
      'conducted_by_employee_id': conductedByEmployeeId,
      'feedback': feedback,
      'status': status,
    }).select('id').single();
    return (row['id'] as num).toInt();
  }

  @override
  Future<List<SiteVisit>> getSiteVisits({
    int workspaceId = 1,
    int? leadId,
    int? employeeId,
    String? status,
  }) async {
    var q = _sb.from('site_visits').select().eq('workspace_id', workspaceId);
    if (leadId != null) q = q.eq('lead_id', leadId);
    if (employeeId != null) q = q.eq('conducted_by_employee_id', employeeId);
    if (status != null && status.isNotEmpty && status != 'all') q = q.eq('status', status);
    final rows = await q.order('scheduled_date', ascending: false);
    return rows.map<SiteVisit>((r) => SiteVisit.fromJson(Map<String, dynamic>.from(r))).toList();
  }

  @override
  Future<void> updateSiteVisitStatus(
    int visitId,
    String status, {
    String? feedback,
    DateTime? nextFollowUpDate,
  }) async {
    await _sb.from('site_visits').update({
      'status': status,
      if (feedback != null) 'feedback': feedback,
      if (nextFollowUpDate != null) 'next_follow_up_date': nextFollowUpDate.toIso8601String(),
    }).eq('id', visitId);
  }

  @override
  Future<int> convertLeadToCustomer(int leadId) async {
    final res = await _sb.rpc('convert_lead_to_customer', params: {'p_lead_id': leadId});
    final m = Map<String, dynamic>.from(res as Map);
    return (m['customer_id'] as num).toInt();
  }

  @override
  Future<Map<String, dynamic>> getCustomerCrmProfile(int customerId) async {
    final cust = await _sb.from('customers').select().eq('id', customerId).maybeSingle();
    final followUps = await getFollowUps(customerId: customerId);
    final docs = await getDocuments(entityType: 'customer', entityId: customerId);
    return {
      'customer': cust,
      'followUps': followUps,
      'documents': docs,
    };
  }

  @override
  Future<int> createFollowUp({
    int workspaceId = 1,
    int? leadId,
    int? customerId,
    int? employeeId,
    required DateTime scheduledDate,
    String status = 'pending',
    String? remarks,
  }) async {
    final row = await _sb.from('crm_follow_ups').insert({
      'workspace_id': workspaceId,
      'lead_id': leadId,
      'customer_id': customerId,
      'employee_id': employeeId,
      'scheduled_date': scheduledDate.toIso8601String(),
      'status': status,
      'remarks': remarks,
    }).select('id').single();
    return (row['id'] as num).toInt();
  }

  @override
  Future<List<Map<String, dynamic>>> getFollowUps({
    int workspaceId = 1,
    int? leadId,
    int? customerId,
    int? employeeId,
    String? status,
  }) async {
    var q = _sb.from('crm_follow_ups').select().eq('workspace_id', workspaceId);
    if (leadId != null) q = q.eq('lead_id', leadId);
    if (customerId != null) q = q.eq('customer_id', customerId);
    if (employeeId != null) q = q.eq('employee_id', employeeId);
    if (status != null && status.isNotEmpty && status != 'all') q = q.eq('status', status);
    final rows = await q.order('scheduled_date', ascending: true);
    return rows.map((e) => Map<String, dynamic>.from(e)).toList();
  }

  @override
  Future<void> updateFollowUpStatus(
    int followUpId,
    String status, {
    String? remarks,
    DateTime? rescheduleDate,
  }) async {
    await _sb.from('crm_follow_ups').update({
      'status': status,
      if (remarks != null) 'remarks': remarks,
      if (rescheduleDate != null) 'scheduled_date': rescheduleDate.toIso8601String(),
    }).eq('id', followUpId);
  }

  @override
  Future<int> getOverdueFollowUpsCount({int workspaceId = 1}) async {
    final rows = await _sb
        .from('crm_follow_ups')
        .select('id')
        .eq('workspace_id', workspaceId)
        .eq('status', 'pending')
        .lt('scheduled_date', DateTime.now().toIso8601String());
    return rows.length;
  }

  @override
  Future<int> addDocument({
    int workspaceId = 1,
    required String entityType,
    required int entityId,
    required String documentType,
    required String title,
    required String filePath,
    int fileSize = 0,
    int? uploadedBy,
  }) async {
    String storedPath = filePath;
    final file = File(filePath);
    if (await file.exists()) {
      final fileName = filePath.split(RegExp(r'[/\\]')).last;
      final objPath = 'ws_$workspaceId/${entityType}_$entityId/${DateTime.now().millisecondsSinceEpoch}_$fileName';
      final bytes = await file.readAsBytes();
      await _sb.storage.from('crm-documents').uploadBinary(
            objPath,
            bytes,
            fileOptions: const FileOptions(upsert: true),
          );
      storedPath = objPath;
    }

    final row = await _sb.from('crm_documents').insert({
      'workspace_id': workspaceId,
      'entity_type': entityType,
      'entity_id': entityId,
      'document_type': documentType,
      'title': title,
      'file_path': storedPath,
      'file_size': fileSize,
      'uploaded_by': uploadedBy,
    }).select('id').single();
    return (row['id'] as num).toInt();
  }

  @override
  Future<List<Map<String, dynamic>>> getDocuments({
    int workspaceId = 1,
    required String entityType,
    required int entityId,
  }) async {
    final rows = await _sb
        .from('crm_documents')
        .select()
        .eq('workspace_id', workspaceId)
        .eq('entity_type', entityType)
        .eq('entity_id', entityId)
        .order('created_at', ascending: false);

    final out = <Map<String, dynamic>>[];
    for (final raw in rows) {
      final m = Map<String, dynamic>.from(raw);
      final fp = m['file_path']?.toString() ?? '';
      if (fp.isNotEmpty && !fp.startsWith('http') && !fp.startsWith('/')) {
        try {
          m['signed_url'] = await _sb.storage.from('crm-documents').createSignedUrl(fp, 3600);
        } catch (_) {}
      }
      out.add(m);
    }
    return out;
  }

  @override
  Future<void> deleteDocument(int documentId) async {
    final doc = await _sb.from('crm_documents').select('file_path').eq('id', documentId).maybeSingle();
    final fp = doc?['file_path']?.toString();
    if (fp != null && fp.isNotEmpty && !fp.startsWith('http') && !fp.startsWith('/')) {
      try {
        await _sb.storage.from('crm-documents').remove([fp]);
      } catch (_) {}
    }
    await _sb.from('crm_documents').delete().eq('id', documentId);
  }
}
